import Foundation
import SystemConfiguration
import Darwin

let home = FileManager.default.homeDirectoryForCurrentUser
let root = home.appendingPathComponent("Library/Application Support/XaryProxySync")
let owned = root.appendingPathComponent("managed")
let status = root.appendingPathComponent("status")
let runtime = home.appendingPathComponent("Applications/XaryNative.app/Contents/Resources/runtime")
let proxy = "http://127.0.0.1:10810"
let variables = [("NO_PROXY","localhost,127.0.0.1,::1,[::1],.local,169.254.0.0/16,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16"),("HTTPS_PROXY",proxy),("HTTP_PROXY",proxy),("NODE_USE_ENV_PROXY","1")]
func cmd(_ path:String, _ args:[String]) -> (Int32,String) {
    let p=Process(), pipe=Pipe()
    p.executableURL=URL(fileURLWithPath:path)
    p.arguments=args
    p.standardOutput=pipe
    p.standardError=FileHandle.nullDevice
    do {try p.run()} catch {return (-1,"")}
    let data=pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus,String(decoding:data,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines))
}
func env(_ k:String) -> String {cmd("/bin/launchctl",["getenv",k]).1}
func enabled(_ d:[String:Any]) -> Bool {
    return ["HTTP","HTTPS"].allSatisfy {k in
        d[k+"Enable"] as? Int == 1 && d[k+"Port"] as? Int == 10810 && d[k+"Proxy"] as? String == "127.0.0.1"
    }
}
func activePID() -> Int32 {
    guard let d=SCDynamicStoreCopyProxies(nil) as? [String:Any],enabled(d),
      let str=try? String(contentsOf:runtime.appendingPathComponent("xray.pid"),encoding:.utf8),
      let pid=Int32(str.trimmingCharacters(in:.whitespacesAndNewlines)),pid>1 else {return 0}
    var name=[CChar](repeating:0,count:4096)
    guard proc_pidpath(pid,&name,UInt32(name.count))>0,
          String(cString:name)==runtime.appendingPathComponent("xray").path else {return 0}
    return pid
}
func listener(_ pid:Int32) -> Bool {
    guard pid>1 else {return false}
    let rows=cmd("/usr/sbin/lsof",["-nP","-iTCP:10810","-sTCP:LISTEN","-Fp"]).1.components(separatedBy:"\n")
    return rows.filter{$0.hasPrefix("p")}==["p"+String(pid)]
}
func record(_ s:String) {
    let prior=(try? String(contentsOf:status,encoding:.utf8)) ?? ""
    if prior != s {try? s.write(to:status,atomically:true,encoding:.utf8)}
}
func releaseVars() -> Bool {
    if !FileManager.default.fileExists(atPath:owned.path) {return true}
    var ok=true
    for (k,v) in variables.reversed() where env(k)==v {
        if cmd("/bin/launchctl",["unsetenv",k]).0 != 0 {ok=false}
    }
    if ok {try? FileManager.default.removeItem(at:owned)}
    return ok
}
func syncVars(_ on:Bool) -> String {
    if !on {return releaseVars() ? "inactive" : "unset-failed"}
    if FileManager.default.fileExists(atPath:owned.path) {
        if variables.allSatisfy({env($0.0)==$0.1}) {return "active"}
        if !releaseVars() {return "unset-failed"}
    }
    for k in ["https_proxy","http_proxy","no_proxy","ALL_PROXY","all_proxy"]+variables.map({$0.0}) {
        if !env(k).isEmpty {return "existing-"+k}
    }
    do {try "1".write(to:owned,atomically:true,encoding:.utf8)} catch {return "state-error"}
    for (k,v) in variables {
        if cmd("/bin/launchctl",["setenv",k,v]).0 != 0 || env(k) != v {
            _=releaseVars()
            return "set-failed-"+k
        }
    }
    return "active"
}
if CommandLine.arguments.contains("--check") {
    let pid=activePID()
    print("Xary:",pid,"listener:",listener(pid))
    for (k,v) in variables {print(k,env(k)==v ? "OK" : "absent or different")}
    exit(0)
}
if CommandLine.arguments.contains("--remove") {exit(releaseVars() ? 0 : 1)}
if CommandLine.arguments.contains("--selftest") {
    var d:[String:Any]=["HTTPEnable":1,"HTTPSEnable":1,"HTTPProxy":"127.0.0.1","HTTPSProxy":"127.0.0.1","HTTPPort":10810,"HTTPSPort":10810]
    precondition(enabled(d))
    for key in d.keys { var b=d; b.removeValue(forKey:key); precondition(!enabled(b)) }
    d["HTTPSEnable"]=0;precondition(!enabled(d))
    d["HTTPSEnable"]=1; d["HTTPSPort"]=10809;precondition(!enabled(d))
    print("state checks passed");exit(0)
}
guard CommandLine.arguments.contains("--watch") else {exit(2)}
var last:Int32 = -1
var checked=Date.distantPast
while true {
    autoreleasepool {
        let pid=activePID()
        if pid != last || Date().timeIntervalSince(checked)>60 {
            let on=listener(pid)
            let result=syncVars(on)
            record(result)
            last=(pid>0 && !on) ? -1 : pid
            checked=Date()
        }
    }
    Thread.sleep(forTimeInterval:4)
}
