#pragma once
#import <Foundation/Foundation.h>
#import <SystemConfiguration/SystemConfiguration.h>
#include <arpa/inet.h>
#include <pwd.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
#include <libproc.h>
#include <sys/proc_info.h>
#include <string.h>
#include <stdlib.h>
#include <stdbool.h>
#include <stdint.h>

#include "Common.h"
static uid_t USER_ID;
static gid_t USER_GROUP;
static char CORE_PATH[PATH_MAX],MODE_PATH[PATH_MAX],PAUSE_PATH[PATH_MAX];
static bool setupUser(uid_t uid){
 if(uid<501)return false;
 struct passwd *pw=getpwuid(uid);
 if(!pw||pw->pw_uid!=uid||!pw->pw_dir||pw->pw_dir[0]!='/'||pw->pw_gid==0||strlen(pw->pw_dir)>PATH_MAX-125)return false;
 USER_ID=uid;USER_GROUP=pw->pw_gid;
 snprintf(CORE_PATH,sizeof(CORE_PATH),"%s/Applications/XaryNative.app/Contents/Resources/runtime/xray",pw->pw_dir);
 snprintf(MODE_PATH,sizeof(MODE_PATH),"%s/Applications/XaryNative.app/Contents/Resources/runtime/mode.txt",pw->pw_dir);
 snprintf(PAUSE_PATH,sizeof(PAUSE_PATH),"%s/Library/Application Support/XaryChatGPTRelay/paused",pw->pw_dir);
 return true;
}
typedef enum {G_OK,G_OTHER_USER,G_NO_PROXY,G_DIRECT,G_UNKNOWN_MODE,G_NO_CORE,G_NO_LISTENER,G_NO_DNS,G_HOST_OVERRIDE,G_PORT_IN_USE,G_WORKER_FAILED,G_SYSTEM_DENIED,G_NO_ROUTE,G_STOPPING,G_PAUSED} GateStatus;
static const char *statusName(GateStatus s){
 switch(s){
 case G_OK:return "active";
 case G_OTHER_USER:return "different-user";
 case G_NO_PROXY:return "system-proxy-off";
 case G_DIRECT:return "direct-mode";
 case G_UNKNOWN_MODE:return "mode-unavailable";
 case G_NO_CORE:return "core-off";
 case G_NO_LISTENER:return "waiting-for-xary";
 case G_NO_DNS:return "waiting-for-dns";
 case G_HOST_OVERRIDE:return "other-domain-rule";
 case G_PORT_IN_USE:return "local-port-unavailable";
 case G_WORKER_FAILED:return "worker-not-ready";
 case G_SYSTEM_DENIED:return "system-refused-temporary-dns";
 case G_NO_ROUTE:return "temporary-route-unconfirmed";
 case G_STOPPING:return "stopped";
 case G_PAUSED:return "paused";
 }
 return "invalid";
}
static bool systemReady(NSDictionary *p){
 for(NSString *key in @[@"HTTP",@"HTTPS"]){
  if(![p[[key stringByAppendingString:@"Enable"]] isEqual:@1] ||
     ![p[[key stringByAppendingString:@"Port"]] isEqual:@(PROXY_PORT)] ||
     ![p[[key stringByAppendingString:@"Proxy"]] isEqual:@"127.0.0.1"])return false;
 }
 return true;
}
static GateStatus modeStatus(const char *s){
 if(!strcmp(s,"rule")||!strcmp(s,"global"))return G_OK;
 return !strcmp(s,"direct")?G_DIRECT:G_UNKNOWN_MODE;
}
static GateStatus readMode(void){
 int fd=open(MODE_PATH,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC);
 if(fd<0)return G_UNKNOWN_MODE;
 struct stat statbuf;char s[32]={0};ssize_t n=0;
 if(!fstat(fd,&statbuf)&&S_ISREG(statbuf.st_mode)&&statbuf.st_uid==USER_ID&&statbuf.st_size<31)
    n=read(fd,s,sizeof(s)-1);
 close(fd);
 if(n<=0||memchr(s,0,(size_t)n))return G_UNKNOWN_MODE;
 while(n>0&&(s[n-1]=='\r'||s[n-1]=='\n'||s[n-1]==' '))s[--n]=0;
 return modeStatus(s);
}
static bool matchesCore(pid_t p){
 char path[PROC_PIDPATHINFO_MAXSIZE]={0};
 struct proc_bsdinfo b={0};
 if(p<2||proc_pidinfo(p,PROC_PIDTBSDINFO,0,&b,sizeof(b))!=(int)sizeof(b)||b.pbi_uid!=USER_ID)return false;
 return proc_pidpath(p,path,sizeof(path))>0&&!strcmp(path,CORE_PATH);
}
static bool listeningSocket(pid_t p,int fd){
 struct socket_fdinfo si={0};
 if(fd<0||proc_pidfdinfo(p,fd,PROC_PIDFDSOCKETINFO,&si,sizeof(si))!=(int)sizeof(si))return false;
 const struct tcp_sockinfo *tcp=&si.psi.soi_proto.pri_tcp;
 const struct in_sockinfo *in=&tcp->tcpsi_ini;
 return si.psi.soi_kind==SOCKINFO_TCP&&tcp->tcpsi_state==TSI_S_LISTEN&&
   (in->insi_vflag&INI_IPV4)&&ntohs((uint16_t)in->insi_lport)==PROXY_PORT&&
   in->insi_laddr.ina_46.i46a_addr4.s_addr==htonl(INADDR_LOOPBACK);
}
static int findListener(pid_t p){
 int n=proc_pidinfo(p,PROC_PIDLISTFDS,0,NULL,0);if(n<=0||n>1024*1024)return -1;
 n+=4096;
 struct proc_fdinfo *files=calloc(1,n);if(!files)return -1;
 n=proc_pidinfo(p,PROC_PIDLISTFDS,0,files,n)/(int)sizeof(struct proc_fdinfo);
 int out=-1;
 for(int i=0;i<n;i++){
  if(files[i].proc_fdtype==PROX_FDTYPE_SOCKET&&listeningSocket(p,files[i].proc_fd)){out=files[i].proc_fd;break;}
 }
 free(files);return out;
}
typedef struct {pid_t pid;int fd;} Xary;
static GateStatus locate(Xary *core){
 if(matchesCore(core->pid)&&listeningSocket(core->pid,core->fd))return G_OK;
 *core=(Xary){0,-1};
 pid_t pids[8192];
 int n=proc_listpids(PROC_UID_ONLY,USER_ID,pids,sizeof(pids))/(int)sizeof(pid_t);
 GateStatus result=G_NO_CORE;
 for(int i=0;i<n;i++){
  char name[128]={0};
  if(proc_name(pids[i],name,sizeof(name))<=0||strcmp(name,"xray")||!matchesCore(pids[i]))continue;
  result=G_NO_LISTENER;
  int fd=findListener(pids[i]);
  if(fd>=0){core->pid=pids[i];core->fd=fd;return G_OK;}
 }
 return result;
}
static GateStatus eligibility(Xary *core){
 uid_t uid=0;gid_t gid=0;CFStringRef user=SCDynamicStoreCopyConsoleUser(NULL,&uid,&gid);
 if(user)CFRelease(user);
 if(uid!=USER_ID||gid!=USER_GROUP)return G_OTHER_USER;
 struct stat st;if(lstat(PAUSE_PATH,&st)==0)return G_PAUSED;
 NSDictionary *p=CFBridgingRelease(SCDynamicStoreCopyProxies(NULL));
 if(!systemReady(p))return G_NO_PROXY;
 GateStatus mode=readMode();if(mode!=G_OK)return mode;
 return locate(core);
}
