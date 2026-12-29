#import "Gate.h"
#include <spawn.h>
#include <sys/wait.h>
#include <mach-o/dyld.h>
#include <sys/file.h>
static volatile sig_atomic_t quitting=0;
static void requestStop(int sig){(void)sig;quitting=1;}
static GateStatus lastState=G_STOPPING;
static bool testing=false;
static void report(GateStatus s){
 if(testing||s==lastState)return;
 char record[192];
 int n=snprintf(record,sizeof(record),"%s\n",statusName(s));
 char tmp[]=SERVICE_STATE".XXXXXX";
 int fd=mkstemp(tmp);
 if(fd<0)return;
 bool ok=write(fd,record,n)==n&&fchmod(fd,0644)==0;
 close(fd);
 if(!ok||rename(tmp,SERVICE_STATE))unlink(tmp);else lastState=s;
}
static bool readResolver(struct in_addr *ns){
 FILE *f=fopen("/etc/resolv.conf","r");if(!f)return false;
 char line[512],ip[64];bool ok=false;
 while(fgets(line,sizeof(line),f)){
  if(sscanf(line,"nameserver %63s",ip)==1&&inet_pton(AF_INET,ip,ns)==1&&ns->s_addr!=0){ok=true;break;}
 }
 fclose(f);return ok;
}
static bool conflict(void){
 struct stat st;
 if(lstat("/etc/resolver/chatgpt.com",&st)==0)return true;
 FILE *f=fopen("/etc/hosts","r");
 if(f){
  char line[2048];
  while(fgets(line,sizeof(line),f)){
   char *comment=strchr(line,'#');if(comment)*comment=0;
   char *save=NULL,*x=strtok_r(line," \t\r\n",&save);
   while(x&&(x=strtok_r(NULL," \t\r\n",&save))){
    if(!strcasecmp(x,TARGET)||!strcasecmp(x,TARGET ".")){fclose(f);return true;}
   }
  }
  fclose(f);
 }
 NSArray *patterns=@[@"State:/Network/Service/.*/DNS"];
 NSDictionary *settings=CFBridgingRelease(SCDynamicStoreCopyMultiple(NULL,NULL,(__bridge CFArrayRef)patterns));
 for(NSDictionary *d in settings.allValues){
  if(![d isKindOfClass:NSDictionary.class])continue;
  for(NSString *domain in d[@"SupplementalMatchDomains"]){
   if([domain isKindOfClass:NSString.class]&&([domain.lowercaseString isEqual:@"chatgpt.com"]||[domain.lowercaseString isEqual:@"chatgpt.com."]))return true;
  }
 }
 return false;
}
static bool resolvesLocal(void){
 struct addrinfo hints={.ai_family=AF_INET,.ai_socktype=SOCK_STREAM},*res=NULL;
 int rc=getaddrinfo(TARGET,"443",&hints,&res);
 bool local=rc==0&&res!=NULL;
 for(struct addrinfo *it=res;it;it=it->ai_next)if(((struct sockaddr_in*)it->ai_addr)->sin_addr.s_addr!=htonl(INADDR_LOOPBACK))local=false;
 if(res)freeaddrinfo(res);
 return local;
}
typedef struct {int fd;pid_t pid;unsigned tcp,dns;Xary core;struct in_addr ns;SCDynamicStoreRef store;CFStringRef key;} Relay;
static Relay blank(void){Relay v={.fd=-1};return v;}
static int spawnChild(const char *bin,pid_t *child,int fds[4],struct in_addr dns,pid_t core){
 posix_spawnattr_t attr;posix_spawn_file_actions_t actions;
 if(posix_spawnattr_init(&attr))return 1;
 if(posix_spawn_file_actions_init(&actions)){posix_spawnattr_destroy(&attr);return 2;}
 int rc=posix_spawnattr_setflags(&attr,POSIX_SPAWN_CLOEXEC_DEFAULT);
 int clone[4]={-1,-1,-1,-1};
 for(int i=0;!rc&&i<4;i++){
  clone[i]=fcntl(fds[i],F_DUPFD_CLOEXEC,64);
  if(clone[i]<0){rc=3;break;}
  rc=posix_spawn_file_actions_adddup2(&actions,clone[i],DATAFD+i);
 }
 for(int i=0;!rc&&i<3;i++)rc=posix_spawn_file_actions_addopen(&actions,i,"/dev/null",i?O_WRONLY:O_RDONLY,0);
 char uid[24],ns[INET_ADDRSTRLEN]={0},pid[24];
 snprintf(uid,sizeof(uid),"%d",USER_ID);snprintf(pid,sizeof(pid),"%d",core);
 if(!inet_ntop(AF_INET,&dns,ns,sizeof(ns)))rc=4;
 char *const args[]={(char*)bin,uid,ns,pid,NULL};
 char *const environment[]={"PATH=/usr/bin:/bin:/usr/sbin:/sbin","LANG=C",NULL};
 if(!rc)rc=posix_spawn(child,bin,&actions,&attr,args,environment);
 for(int i=0;i<4;i++)if(clone[i]>=0)close(clone[i]);
 posix_spawn_file_actions_destroy(&actions);posix_spawnattr_destroy(&attr);return rc;
}
static void deactivate(Relay *r){
 if(r->store){
  if(r->key)SCDynamicStoreRemoveValue(r->store,r->key);
  CFRelease(r->store);
 }
 if(r->key)CFRelease(r->key);
 if(r->fd>=0)close(r->fd);
 if(r->pid>1){
  for(int i=0;i<50;i++){
   pid_t code=waitpid(r->pid,NULL,WNOHANG);if(code==r->pid|| (code<0&&errno==ECHILD))break;
   if(i==20)kill(r->pid,SIGTERM);
   if(i==49){kill(r->pid,SIGKILL);waitpid(r->pid,NULL,0);break;}
   usleep(40000);
  }
 }
 *r=blank();
}
static bool alive(Relay *r){
 if(r->pid<=1||r->fd<0)return false;
 struct pollfd p={.fd=r->fd,.events=POLLIN};
 int rc=poll(&p,1,0);
 return rc==0||(rc<0&&errno==EINTR);
}
static GateStatus activate(Relay *r,Xary core,struct in_addr ns,const char *worker){
 if(!testing&&conflict())return G_HOST_OVERRIDE;
 unsigned tcp=testing?0:APP_PORT,dns=0;
 int fds[4]={-1,-1,-1,-1},pair[2]={-1,-1};
 GateStatus result=G_PORT_IN_USE;
 fds[0]=bound(SOCK_STREAM,&tcp);if(fds[0]<0)goto cleanup;
 for(int i=0;i<8;i++){
  dns=0;fds[1]=bound(SOCK_DGRAM,&dns);if(fds[1]<0)break;
  fds[2]=bound(SOCK_STREAM,&dns);if(fds[2]>=0)break;
  close(fds[1]);fds[1]=-1;
 }
 if(fds[2]<0)goto cleanup;
 result=G_WORKER_FAILED;
 if(socketpair(AF_UNIX,SOCK_STREAM,0,pair)<0)goto cleanup;
 r->fd=pair[0];fds[3]=pair[1];r->core=core;r->ns=ns;r->tcp=tcp;r->dns=dns;
 if(spawnChild(worker,&r->pid,fds,ns,core.pid))goto cleanup;
 struct pollfd ready={.fd=r->fd,.events=POLLIN};
 if(poll(&ready,1,4500)<=0)goto cleanup;
 char c;if(recv(r->fd,&c,1,0)!=1||c!='R')goto cleanup;
 result=G_OK;
 cleanup:
 for(int i=0;i<4;i++)if(fds[i]>=0)close(fds[i]);
 if(result!=G_OK||testing)return result;
 if(!alive(r)||quitting)return G_WORKER_FAILED;
 Xary verify=core;
 if(eligibility(&verify)!=G_OK||verify.pid!=core.pid)return G_NO_CORE;
 r->store=SCDynamicStoreCreate(NULL,CFSTR("Xary ChatGPT Relay"),NULL,NULL);
 if(!r->store)return G_SYSTEM_DENIED;
 NSString *key=[NSString stringWithFormat:@"State:/Network/Service/%@/DNS",[NSUUID UUID].UUIDString];
 NSDictionary *settings=@{@"ServerAddresses":@[@"127.0.0.1"],@"ServerPort":@(dns),@"SupplementalMatchDomains":@[@"chatgpt.com"],@"SupplementalMatchOrders":@[@101],@"SupplementalMatchDomainsNoSearch":@1,@"SearchOrder":@101,@"ServerTimeout":@2};
 if(!SCDynamicStoreAddTemporaryValue(r->store,(__bridge CFStringRef)key,(__bridge CFDictionaryRef)settings))return G_SYSTEM_DENIED;
 r->key=CFBridgingRetain(key);
 for(int i=0;i<14&&!quitting&&alive(r);i++){
  usleep(350000);
  if(resolvesLocal())return G_OK;
 }
 return G_NO_ROUTE;
}
static GateStatus conditions(Xary *value,struct in_addr *ns){
 GateStatus g=eligibility(value);
 if(g!=G_OK)return g;
 return readResolver(ns)?G_OK:G_NO_DNS;
}
static bool changed(const Relay *r,Xary core,struct in_addr ns){
 return r->pid&&(r->core.pid!=core.pid||r->core.fd!=core.fd||r->ns.s_addr!=ns.s_addr);
}
static int loopService(void){
 Relay r=blank();Xary core={0,-1};
 unsigned delay=1;uint64_t retry=0;
 while(!quitting){
  @autoreleasepool{
   struct in_addr ns={0};
   GateStatus gate=conditions(&core,&ns);
   if(r.pid&&(gate!=G_OK||changed(&r,core,ns)||!alive(&r))){
    bool failed=gate==G_OK&&!changed(&r,core,ns);
    deactivate(&r);report(gate==G_OK?G_WORKER_FAILED:gate);
    retry=failed?millis()+3000:0;
   }
   if(gate!=G_OK){report(gate);delay=1;retry=0;}
   else if(!r.pid&&millis()>=retry){
    GateStatus status=activate(&r,core,ns,WORKER_EXEC);
    if(status!=G_OK){
     deactivate(&r);retry=millis()+delay*1000;
     if(delay<20)delay*=2;
    }else{delay=1;retry=0;}
    report(status);
   }
   if(!quitting){
    int ms=r.pid?1500:(gate==G_NO_PROXY||gate==G_OTHER_USER||gate==G_DIRECT?3000:1800);
    struct pollfd control={.fd=r.fd,.events=POLLIN};
    poll(&control,1,ms);
   }
  }
 }
 deactivate(&r);report(G_STOPPING);return 0;
}
static int localPreview(const char *worker){
 if(getuid()==0||geteuid()==0||!setupUser(getuid()))return 2;
 testing=true;
 Xary core={0,-1};struct in_addr dns={0};
 GateStatus status=conditions(&core,&dns);
 if(status!=G_OK){fprintf(stderr,"preflight: %s\n",statusName(status));return 3;}
 Relay r=blank();
 status=activate(&r,core,dns,worker);
 if(status!=G_OK){fprintf(stderr,"preflight: %s\n",statusName(status));deactivate(&r);return 4;}
 printf("preview port=%u resolver=%u\n",r.tcp,r.dns);fflush(stdout);
 uint64_t deadline=millis()+45000;
 while(!quitting&&alive(&r)&&millis()<deadline)usleep(80000);
 deactivate(&r);puts("preview stopped");return 0;
}
static int tests(void){
 NSDictionary *valid=@{@"HTTPEnable":@1,@"HTTPSEnable":@1,@"HTTPProxy":@"127.0.0.1",@"HTTPSProxy":@"127.0.0.1",@"HTTPPort":@10810,@"HTTPSPort":@10810};
 if(!systemReady(valid))return 1;
 for(NSString *key in valid){
  NSMutableDictionary *bad=valid.mutableCopy;
  [bad removeObjectForKey:key];if(systemReady(bad))return 2;
  bad[key]=@0;if(systemReady(bad))return 3;
 }
 if(modeStatus("global")!=G_OK||modeStatus("rule")!=G_OK||modeStatus("direct")!=G_DIRECT||modeStatus("fake")!=G_UNKNOWN_MODE)return 4;
 Relay r=blank();r.pid=11;r.core=(Xary){12,7};r.ns.s_addr=15;
 struct in_addr b={.s_addr=20};
 if(changed(&r,r.core,r.ns)||!changed(&r,(Xary){13,7},r.ns)||!changed(&r,r.core,b))return 5;
 if(listeningSocket(0,-1)||matchesCore(getpid()))return 6;
 unsigned port=0;int fd=bound(SOCK_STREAM,&port);
 if(fd<0)return 7;int other=bound(SOCK_STREAM,&port);close(fd);if(other>=0){close(other);return 8;}
 puts("gate tests: enabled, disabled, wrong port, wrong address, rule/global/direct, replaced process, DNS change and port collision passed");
 return 0;
}
int main(int argc,char**argv){
 @autoreleasepool {
  signal(SIGTERM,requestStop);signal(SIGHUP,requestStop);signal(SIGINT,requestStop);signal(SIGPIPE,SIG_IGN);
  if(argc==2&&!strcmp(argv[1],"--selftest"))return tests();
  if(argc==3&&!strcmp(argv[1],"--preview"))return localPreview(argv[2]);
  if(argc==2&&!strcmp(argv[1],"--check")){
    if(!setupUser(getuid()))return 2;
    Xary x={0,-1};struct in_addr ns={0};
    printf("xary=%s\n",statusName(conditions(&x,&ns)));return 0;
  }
  uid_t owner=0;
  if(argc!=3||strcmp(argv[1],"--service")||geteuid()!=0||getuid()!=0||!numericUID(argv[2],&owner)||!setupUser(owner))return 2;
  return loopService();
 }
}
