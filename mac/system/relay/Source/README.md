# 源码说明

- `Supervisor.m` 负责检查启动条件、申请回环套接字、创建临时分域解析、监控工作进程和恢复原网络状态。
- `Gate.h` 核对登录用户、系统代理、Xary 路由模式和内核监听端口。用户目录由系统账号信息生成。
- `RelayWorker.c` 在降低权限后处理本机 TCP、UDP 套接字。转发出口固定为 Xary 的 HTTP CONNECT 入口，目标固定为 ChatGPT 主域名的 443 端口。
- `Common.h` 包含端口、进程间描述符编号和网络初始化函数。

## 本地构建

在安装了 Apple Command Line Tools 的 Apple 芯片 Mac 上，复制 `Source` 到单独的工作目录，在复制的目录中执行以下命令。

```sh
/bin/zsh build.sh
./XaryChatGPTRelay --selftest
./XaryChatGPTRelay --check
```

构建脚本只生成本地签名的两个程序，不安装服务。`--selftest` 使用临时回环端口。`--check` 仅读取 Xary 的启用条件。程序需要先由安装脚本固定到管理员所有的系统目录，再交给 launchd 启动。

随包安装脚本对二进制和提权脚本的 SHA-256 有固定校验。自行更改代码后不要覆盖原发布目录中的文件。若要重新打包，须复核代码、重新生成安装文件和发布清单中的校验值，并重新测试。
