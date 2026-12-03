# Claude 连接自检

一个中文 macOS 桌面工具，用来在打开「Claude 连接」客户端前，确认本机代理能按预期访问检测站点。每项检查都有单独的结果、耗时或故障提示。

## 使用

1. 在 macOS 15 或更新版本上打开「Claude 连接自检」。Apple Silicon 用户可以从 [GitHub Releases](https://github.com/YongleEncyclopedia/claude-preflight/releases) 下载应用压缩包。发布包采用本地临时签名，尚无 Apple Developer ID 公证。也可以按下方步骤从源码构建。
2. 启动自己的代理软件，核对本机 SOCKS5 或混合端口。助手优先使用上次检查的端口，首次运行时读取已启用的本机系统 SOCKS 端口，缺省为 10808。
3. 点击「开始自检」。三项全部通过后，点击「打开 Claude 连接」，在已安装的客户端中使用相同端口建立连接。启动入口按 macOS 应用标识 `local.claude.connection` 查找客户端。

| 检查 | 通过条件 |
| --- | --- |
| 本机代理 | 127.0.0.1 上的端口接受免认证 SOCKS5 握手 |
| 出口地区 | 通过该端口访问 www.cloudflare.com 的 HTTPS trace 接口，响应状态为 200 且地区为 US |
| HTTPS 连通性 | 通过该端口访问 www.google.com/generate_204，响应状态为 204 |

两次 HTTPS 请求都明确指定 SOCKS5 代理并由代理解析域名。分流规则会影响结果，请让检测站点和客户端网关走同一节点。通过表示这些检测站点在检查时可达，实际的 Claude 服务连接由客户端建立。每次检测由用户手动发起，本地仅记住所选端口。

## 从源码构建

需要 macOS 15 或更新版本，以及支持 Swift 5.9 或更新版本的 Xcode Command Line Tools。在项目目录执行以下命令。

```sh
./scripts/build.sh
open "build/Claude 连接自检.app"
```

构建脚本使用系统 Swift 编译器，为当前 Mac 的架构生成应用。界面采用 SwiftUI，本机握手使用 Network.framework，HTTPS 检查使用系统 curl。

## 许可证

独立开发的第三方工具，采用 [MIT 许可证](LICENSE)。运行自检只需要本机代理。通过后的启动功能另需安装「Claude 连接」客户端。
