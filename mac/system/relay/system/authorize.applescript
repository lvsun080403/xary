use scripting additions
on run argv
    if (count of argv) is not 3 then error "参数错误。"
    set stageDir to item 1 of argv
    set actionName to item 2 of argv
    set ownerNumber to item 3 of argv
    if actionName is "install" then
        set promptText to "安装 Xary ChatGPT 本机连接服务。跟随 Xary 系统代理，为 chatgpt.com 提供本机 TLS 透传。可卸载。"
    else if actionName is "uninstall" then
        set promptText to "移除 Xary ChatGPT 本机连接服务和对应启动项，保留 Xary、节点和原有分流规则。"
    else
        error "未知操作。"
    end if
    set fileDigest to "0972734ca07fe32db2aaa80816e89b4b8ce05152d763b1122823738b852ae92c"
    set checkedCmd to "set -eu; umask 077; cd /private/tmp; d=$(/usr/bin/mktemp -d /private/tmp/XaryManage.XXXXXXXX); trap '/bin/unlink \"$d/manage.sh\" 2>/dev/null || true; /bin/rmdir \"$d\" 2>/dev/null || true' EXIT; /usr/bin/install -o root -g wheel -m 0500 " & (quoted form of (stageDir & "/manage.sh")) & " \"$d/manage.sh\"; digest=$(/usr/bin/shasum -a 256 \"$d/manage.sh\"); test \"${digest%% *}\" = " & fileDigest & "; /bin/sh \"$d/manage.sh\" " & (quoted form of actionName) & " " & (quoted form of ownerNumber) & " " & (quoted form of stageDir)
    set answerText to do shell script checkedCmd with prompt promptText with administrator privileges
    return answerText
end run
