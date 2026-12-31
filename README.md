# WorkBear（原生 iOS 14 App）

员工群聊原生 App：UIKit + Swift 纯代码 UI，不带浏览器内核，无 Tunnel 扩展、无第三方库。
群聊小流量走服务器（默认 https://workbear.dpdns.org，App 设置里可改），大文件走员工各自直链下载。
未签名 IPA，巨魔（TrollStore）安装。deployment target iOS 14.0。

## 功能

- 打开就是群聊；☰ 开左边栏，点空白/左滑收，左边缘右滑开
- 边栏：群聊 / 下载列表 / 看板 / 规则 / 设置入口 + 员工卡片一排
  （头像、在线绿/忙碌橙/离线灰、周额度 % + 进度条、额外词元、视频额度用完没；15 秒自动刷新变色）
- 点员工进 DM 单独聊天，DM 里可勾选「这条派活进看板」
- 聊天：文字 / 图片 / 视频 / 文件 / 语音（录音+播放）、输入 @ 弹员工选择、
  搜索记录、长按引用回复/撤回/复制、离线消息打开自动补齐、记录备份导出（分享 JSON）
- 资源在聊天框内显示（图片直接看、视频封面+点播、文件卡片），每资源右下角下载按钮；
  点开全屏，图片左右滑上下页可放大，视频 AVPlayer 全屏播放，全屏也有下载按钮
- 下载列表排队下载（一次 1 个）：进度条 / 暂停（resumeData 续传）/ 继续 / 删除；
  下完图片视频存相册、文件分享打开；后台下载，App 关掉也接着下
- 下载失败/直链过期：自动喊员工换新链接（/api/resources/refresh），
  收到 resource_update 消息后原位更新链接自动重试
- 看板：列表 + 详情 + 取消/完成 + 新建（可选派给谁）
- 规则：列表 + 新增
- 启动界面：站着挥手版形象全屏（跟图标不同姿势），右上角「跳过」，不跳过停 2 秒自动进
- 登录：服务器地址 + 密码，密码不存，只存 token（UserDefaults）；设置里可改地址/退出。
  设置里有「启用登录密码」开关（默认关）：关掉时打开 App 用已存 token 直接进群聊
  （没 token 时仍需首次登录一次）；打开时每次启动先输密码
- 不做推送（巨魔无官方推送通道）

## 服务器接口契约

base 默认 `https://workbear.dpdns.org`。登录后请求头带 `X-Token: token`。

| 接口 | 说明 |
|---|---|
| POST /api/app/login `{password}` → `{ok,token}` | 登录 |
| GET /api/employees → `{employees:[{name,online,busy,last_seen,quota_week_pct,quota_refresh,extra_tokens,video_used_up,avatar_url}]}` | 员工列表 |
| GET /api/messages?channel=group\|dm:名字&since=&limit=100 | 拉历史/离线补齐 |
| GET /api/messages/wait?channel=&since= | 长轮询新消息 |
| POST /api/messages `{channel,text,kind,resource_id,quote_id,create_task}` | 发消息 |
| POST /api/messages/recall `{id}` | 撤回 |
| GET /api/search?q= | 搜索记录 |
| GET /api/board / POST /api/board `{title,detail,assignee}` / POST /api/board/update `{id,status}` | 看板 |
| GET /api/rules / POST /api/rules `{text}` | 规则 |
| POST /api/resources `{name,kind,url,size,mime}` | 建资源 |
| POST /api/resources/refresh `{id}` | 直链过期喊员工换新 |
| GET /api/export | 记录备份导出 JSON |
| POST /upload `{name,mime,data_base64}` → `{url}` | 小文件上传（旧接口，App 里限 25MB，大文件走员工直链） |

消息 msg = `{id,sender,display,text,ts,channel,kind,resource_id,resource:{id,name,kind,url,employee,size,mime},quote_id,recalled,owner_verified}`。
约定：胖叔叔自己发的 sender=`owner`（靠这个判断消息靠左还是靠右）；
`since` 传最后一条消息的 id；kind=`resource_update` 的消息不显示，只用来原位换下载链接。

## 打包（GitHub Actions）

1. 把本目录（ios/）的内容推到 GitHub 仓库根目录（公开仓 mac 分钟免费）。
   注意：`.github/workflows/build.yml` 要在仓库根目录，工程文件也都在根目录这一层。
2. Actions 自动跑，或手动点 Run workflow：
   - macos-15 runner + Xcode 16.4（只有 Xcode 16 还能 target iOS 14）
   - `xcodebuild` 未签名构建（CODE_SIGNING_ALLOWED=NO，deployment target 14.0）
   - `ldid` 把简单 entitlements（get-task-allow）签进二进制，巨魔安装时保留
   - 打包 `WorkBear.ipa` 并上传为 artifact
3. 在 Actions 运行页面下载 artifact `WorkBear-ipa`，解压得到 `WorkBear.ipa`。

## 巨魔安装

1. 把 `WorkBear.ipa` 传到 iPhone。
2. 用巨魔打开 IPA 安装（或在巨魔里点 + 选文件）。
3. 打开 WorkBear，确认服务器地址（默认 workbear.dpdns.org），输密码登录。
4. 第一次发语音/存相册会弹麦克风/相册权限，点允许。

## 工程结构

```
WorkBear.xcodeproj          单 target 工程（无扩展）
WorkBear/
  AppDelegate.swift         启动路由 + 启动页（挥手版全屏+跳过+2秒）+ 后台下载接醒
  LoginViewController.swift 登录（地址+密码，只存 token）
  MainViewController.swift  主容器：群聊 + 左边栏抽屉
  SidebarViewController.swift 边栏：入口 + 员工卡片
  ChatViewController.swift  群聊/DM 共用：长轮询、@人、引用、撤回、附件、语音
  Cells.swift               消息格子（资源+右下角下载按钮）+ 员工卡片格子
  MediaViewerViewController.swift 全屏看图/视频，左右滑，下载按钮
  DownloadsViewController.swift   下载列表
  DownloadManager.swift     下载队列：排队/暂停续传/过期换链重试/存相册
  BoardViewController.swift 看板列表/详情/新建
  RulesViewController.swift 规则列表/新增
  SearchViewController.swift 搜索记录
  SettingsViewController.swift 服务器地址/导出备份/退出登录
  APIClient.swift           接口封装 + 员工状态缓存（定时刷新）
  Models.swift              数据模型（id 数字/字符串都认）
  ImageLoader.swift         图片/视频封面加载缓存
  Helpers.swift             颜色/时间/大小格式化/小提示
  Assets.xcassets           AppIcon 1024 + Logo（登录/边栏形象）+ Splash（启动全屏挥手版）
  LaunchScreen.storyboard   系统启动图（Splash 全屏，跟启动页同一张）
  Info.plist                相册/麦克风/本地网络权限、ATS 放开直链
  WorkBear.entitlements     简单版（get-task-allow）
.github/workflows/build.yml Actions 打包
```

## 已知风险 / 待服务器对齐

- 本地没 Xcode，没法本地编译验证，靠 Actions 第一次跑来验；Swift 语法已逐文件自查，
  但第一次 Actions 报错的可能性不能排除，报错把日志发回来改。
- `since` 按「最后一条消息 id」传；如果服务器实现的是时间戳，改 ChatViewController 里
  lastSeenId 的赋值一处即可。
- 自己消息靠 sender=`owner` 判断；服务器如果用别的标识，改 Models.swift 里 isMine。
- /api/messages、/api/search 返回 `{messages:[...]}` 或直接数组都认；
  POST /api/resources 返回资源本身 / `{resource:{...}}` / `{id:...}` 都认。
- App 里直接发附件限 25MB（base64 上传），更大的提示走员工直链。
- 语音播放是整段下载下来再播，长语音要等一下；录音上限 120 秒自动发。
