#include "Common.h"
// No TLS endpoint in this process. A single fixed HTTP CONNECT is the only upstream.
static const char *connectRequest="CONNECT chatgpt.com:443 HTTP/1.1\r\nHost: chatgpt.com:443\r\n\r\n";
static volatile sig_atomic_t done=0;
static _Atomic unsigned streams=0,dnsCount=0,failures=0;
static struct in_addr ordinaryDNS;
static pid_t core=0;
static void stop(int sig){(void)sig;done=1;}
static void limits(int fd,int seconds){
 struct timeval tv={.tv_sec=seconds};int one=1;
 setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&tv,sizeof(tv));
 setsockopt(fd,SOL_SOCKET,SO_SNDTIMEO,&tv,sizeof(tv));
 setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&one,sizeof(one));
}
static int putAll(int fd,const void* buf,size_t size){
 const unsigned char *p=buf;
 while(size){ssize_t n=send(fd,p,size,0);if(n<0&&errno==EINTR)continue;if(n<=0)return -1;p+=n;size-=n;}return 0;
}
static bool getAll(int fd,void* buf,size_t size){
 unsigned char *p=buf;
 while(size){ssize_t n=recv(fd,p,size,0);if(n<0&&errno==EINTR)continue;if(n<=0)return false;p+=n;size-=n;}return true;
}
static int openProxy(void){
 if(core<=1||kill(core,0)<0)return -1;
 int fd=socket(AF_INET,SOCK_STREAM,0);if(fd<0)return -1;limits(fd,8);
 struct sockaddr_in a=localAddress(PROXY_PORT);
 if(connect(fd,(struct sockaddr*)&a,sizeof(a))<0||putAll(fd,connectRequest,strlen(connectRequest))) {close(fd);return -1;}
 char res[4097]={0};size_t n=0;
 while(n<sizeof(res)-1){
   ssize_t x=recv(fd,res+n,1,0);if(x!=1)break;n++;
   if(n>=4&&!memcmp(res+n-4,"\r\n\r\n",4)){
     if(!strncmp(res,"HTTP/1.1 200 ",13)||!strncmp(res,"HTTP/1.0 200 ",13))return fd;
     break;
   }
 }
 close(fd);return -1;
}
static void *stream(void *opaque){
 int client=(int)(intptr_t)opaque;
 limits(client,30);
 int upstream=openProxy();
 if(upstream>=0){
  atomic_store(&failures,0);limits(upstream,30);
  char bytes[32768];
  struct pollfd p[2]={{.fd=client,.events=POLLIN},{.fd=upstream,.events=POLLIN}};
  while(!done&&(p[0].fd>=0||p[1].fd>=0)){
   int ready=poll(p,2,(p[0].fd<0||p[1].fd<0)?15000:-1);
   if(!ready)break;
   if(ready<0){if(errno==EINTR)continue;break;}
   for(int i=0;i<2;i++){
    if(!p[i].revents)continue;
    ssize_t n=recv(p[i].fd,bytes,sizeof(bytes),0);
    int dst=i==0?upstream:client;
    if(n<0&&errno==EINTR)continue;
    if(n<0)goto finish;
    if(n==0){shutdown(dst,SHUT_WR);p[i].fd=-1;continue;}
    if(putAll(dst,bytes,(size_t)n))goto finish;
   }
  }
  finish:close(upstream);
 }else atomic_fetch_add(&failures,1);
 close(client);atomic_fetch_sub(&streams,1);return NULL;
}
static uint16_t u16(const unsigned char *x){return ((uint16_t)x[0]<<8)|x[1];}
static ssize_t externalDNS(const unsigned char *q,size_t n,unsigned char *r,size_t cap,bool tcp){
 int s=socket(AF_INET,tcp?SOCK_STREAM:SOCK_DGRAM,0);if(s<0)return -1;
 struct sockaddr_in a=localAddress(53);a.sin_addr=ordinaryDNS;
 ssize_t ret=-1;limits(s,2);
 if(tcp){
  fcntl(s,F_SETFL,O_NONBLOCK);
  if(connect(s,(struct sockaddr*)&a,sizeof(a))<0&&errno!=EINPROGRESS)goto finish;
  struct pollfd p={.fd=s,.events=POLLOUT};
  int error=0;socklen_t sz=sizeof(error);
  if(poll(&p,1,1200)<=0||getsockopt(s,SOL_SOCKET,SO_ERROR,&error,&sz)||error)goto finish;
  fcntl(s,F_SETFL,0);
  uint16_t len=htons((uint16_t)n);
  if(putAll(s,&len,2)||putAll(s,q,n)||!getAll(s,&len,2))goto finish;
  len=ntohs(len);
  if(len>cap||!getAll(s,r,len))goto finish;
  ret=len;
 }else if(connect(s,(struct sockaddr*)&a,sizeof(a))==0&&send(s,q,n,0)==(ssize_t)n){
  ret=recv(s,r,cap,0);
 }
 finish:close(s);
 return ret>=12&&u16(q)==u16(r)&&(r[2]&0x80)?ret:-1;
}
// Only exact 'chatgpt.com' gets loopback. Subdomain questions use the existing resolver.
static ssize_t answer(const unsigned char *q,size_t n,unsigned char *r,size_t cap,bool tcp){
 if(n<17||u16(q+4)!=1||(q[2]&0xf8)||cap<300)return -1;
 size_t i=12,used=0;char name[256]={0};
 while(i<n&&q[i]){
  unsigned k=q[i++];if(k>63||i+k>=n||used+k+2>sizeof(name))return -1;
  if(used)name[used++]='.';
  for(unsigned j=0;j<k;j++){unsigned char ch=q[i++];if(ch==0||ch=='.'||ch>127)return -1;name[used++]=ch;}
 }
 if(i+5>n||q[i]!=0||u16(q+i+3)!=1)return -1;
 unsigned type=u16(q+i+1);size_t end=i+5;
 if(!strcasecmp(name,TARGET)){
   memcpy(r,q,end);r[2]=0x80|(q[2]&1);r[3]=0x80;memset(r+6,0,6);
   if(type==1){
    const unsigned char record[]={0xc0,12,0,1,0,1,0,0,0,1,0,4,127,0,0,1};
    r[7]=1;memcpy(r+end,record,sizeof(record));end+=sizeof(record);
   }
   return (ssize_t)end;
 }
 const char *suffix="." TARGET;size_t len=strlen(suffix);
 if(used<=len||strcasecmp(name+used-len,suffix))return -1;
 return externalDNS(q,n,r,cap,tcp);
}
typedef struct {int fd;struct sockaddr_in from;unsigned char data[4096];ssize_t n;} DNSJob;
static void *dns(void *ctx){
 DNSJob *j=ctx;bool tcp=j->fd!=-1;
 unsigned char buf[65536];uint16_t count=0;
 if(tcp){
  limits(j->fd,3);
  if(!getAll(j->fd,&count,2))goto finish;
  j->n=ntohs(count);
  if(j->n>(ssize_t)sizeof(j->data)||!getAll(j->fd,j->data,(size_t)j->n))goto finish;
 }
 ssize_t out=answer(j->data,(size_t)j->n,buf,tcp?65535:4096,tcp);
 if(out>0){
  if(tcp){count=htons((uint16_t)out);if(!putAll(j->fd,&count,2))putAll(j->fd,buf,(size_t)out);}
  else sendto(DNSFD,buf,(size_t)out,0,(struct sockaddr*)&j->from,sizeof(j->from));
 }
 finish:if(tcp)close(j->fd);free(j);atomic_fetch_sub(&dnsCount,1);return NULL;
}
static int localClient(int fd){
 struct sockaddr_in a={0};socklen_t len=sizeof(a);int c=accept(fd,(struct sockaddr*)&a,&len);
 if(c>=0&&(a.sin_family!=AF_INET||a.sin_addr.s_addr!=htonl(INADDR_LOOPBACK))){close(c);return -1;}
 if(c>=0&&fcntl(c,F_SETFL,0)<0){close(c);return -1;}
 return c;
}
static void startTask(int listener){
 pthread_t t;
 if(listener==DATAFD){
  int c=localClient(listener);if(c<0)return;
  if(atomic_load(&streams)>=96){close(c);return;}
  atomic_fetch_add(&streams,1);
  if(pthread_create(&t,NULL,stream,(void*)(intptr_t)c)){atomic_fetch_sub(&streams,1);close(c);return;}
 }else{
  DNSJob *j=calloc(1,sizeof(DNSJob));if(!j)return;
  if(listener==DNSFD){
   j->fd=-1;socklen_t len=sizeof(j->from);
   j->n=recvfrom(listener,j->data,sizeof(j->data),0,(struct sockaddr*)&j->from,&len);
   if(j->n<=0||j->from.sin_addr.s_addr!=htonl(INADDR_LOOPBACK)){free(j);return;}
  }else{j->fd=localClient(listener);if(j->fd<0){free(j);return;}}
  if(atomic_load(&dnsCount)>=32){if(j->fd>=0)close(j->fd);free(j);return;}
  atomic_fetch_add(&dnsCount,1);
  if(pthread_create(&t,NULL,dns,j)){atomic_fetch_sub(&dnsCount,1);if(j->fd>=0)close(j->fd);free(j);return;}
 }
 pthread_detach(t);
}
static bool validateFD(int fd,int type){
 struct sockaddr_in addr={0};socklen_t sz=sizeof(addr);
 if(getsockname(fd,(struct sockaddr*)&addr,&sz)<0||addr.sin_family!=AF_INET||addr.sin_addr.s_addr!=htonl(INADDR_LOOPBACK))return false;
 int actual=0;sz=sizeof(actual);
 return !getsockopt(fd,SOL_SOCKET,SO_TYPE,&actual,&sz)&&actual==type;
}
int main(int argc,char **argv){
 if(argc!=4)return 2;
 uid_t uid;
 if(!numericUID(argv[1],&uid))return 3;
 struct passwd *pw=getpwuid(uid);if(!pw||pw->pw_gid==0)return 4;
 gid_t gid=pw->pw_gid;
 if(geteuid()==0&&(setgroups(1,&gid)||setgid(gid)||setuid(uid)))return 5;
 if(getuid()!=uid||geteuid()!=uid||getgid()!=gid||getegid()!=gid)return 6;
 if(inet_pton(AF_INET,argv[2],&ordinaryDNS)!=1||ordinaryDNS.s_addr==0)return 7;
 core=(pid_t)strtol(argv[3],NULL,10);
 if(core<2||kill(core,0)!=0)return 8;
 if(!validateFD(DATAFD,SOCK_STREAM)||!validateFD(DNSFD,SOCK_DGRAM)||!validateFD(DNSTCPFD,SOCK_STREAM))return 9;
 signal(SIGINT,stop);signal(SIGTERM,stop);signal(SIGHUP,stop);signal(SIGPIPE,SIG_IGN);
 for(int i=DATAFD;i<=CONTROLFD;i++)fcntl(i,F_SETFL,O_NONBLOCK);
 if(send(CONTROLFD,"R",1,0)!=1)return 10;
 struct pollfd p[4]={{.fd=DATAFD,.events=POLLIN},{.fd=DNSFD,.events=POLLIN},{.fd=DNSTCPFD,.events=POLLIN},{.fd=CONTROLFD,.events=POLLIN}};
 while(!done){
  int rc=poll(p,4,3000);
  if(rc<0){if(errno==EINTR)continue;break;}
  if(p[3].revents||kill(core,0)<0||atomic_load(&failures)>=3)break;
  for(int i=0;i<3;i++){
   if(p[i].revents&POLLIN)startTask(p[i].fd);
   if(p[i].revents&(POLLHUP|POLLNVAL|POLLERR))done=1;
  }
 }
 return 0;
}
