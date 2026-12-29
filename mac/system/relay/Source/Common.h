#pragma once
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <limits.h>
#include <netdb.h>
#include <poll.h>
#include <pthread.h>
#include <pwd.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>
#define PROXY_PORT 10810
#define SERVICE_PATH "/Library/Application Support/XaryChatGPTRelay/"
#define SERVICE_EXEC SERVICE_PATH "XaryChatGPTRelay"
#define WORKER_EXEC SERVICE_PATH "RelayWorker"
#define KEY_ID "local.xary.chatgpt-relay"
#define SERVICE_STATE "/private/var/run/local.xary.chatgpt-relay.status"
#define DATAFD 51
#define DNSFD 52
#define DNSTCPFD 53
#define CONTROLFD 54
#define APP_PORT 443
#define TARGET "chatgpt.com"
static inline uint64_t millis(void){return clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)/1000000ULL;}
static inline struct sockaddr_in localAddress(unsigned port){
 struct sockaddr_in a={.sin_family=AF_INET,.sin_len=sizeof(a),.sin_port=htons(port),.sin_addr.s_addr=htonl(INADDR_LOOPBACK)};return a;
}
static inline int bound(int type,unsigned *port){
 struct sockaddr_in a=localAddress(*port);
 int fd=socket(AF_INET,type,0);if(fd<0)return -1;
 if(type==SOCK_STREAM){int v=1;setsockopt(fd,SOL_SOCKET,SO_REUSEADDR,&v,sizeof(v));}
 if(bind(fd,(struct sockaddr*)&a,sizeof(a))<0 || (type==SOCK_STREAM&&listen(fd,48)<0)){close(fd);return -1;}
 socklen_t len=sizeof(a);
 if(getsockname(fd,(struct sockaddr*)&a,&len)<0||a.sin_addr.s_addr!=htonl(INADDR_LOOPBACK)){close(fd);return -1;}
 *port=ntohs(a.sin_port);return fd;
}
static inline bool numericUID(const char *text,uid_t *uid){
 if(!text||!*text||strspn(text,"0123456789")!=strlen(text))return false;
 char *end=NULL;unsigned long long v=strtoull(text,&end,10);
 if(*end||v<501||v>=INT_MAX)return false;
 *uid=(uid_t)v;return true;
}
