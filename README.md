# Honya

Honya 是基于 [Mihon](https://github.com/mihonapp/mihon) 二次开发的鸿蒙原生漫画阅读器，使用 ArkTS 和 ArkUI 实现，适配 HarmonyOS 手机和平板。

## 下载与真机安装

- **系统要求**　HarmonyOS 7.0（API 26）。
- **正式版**　应用通过华为审核并上架后，在手机或平板的华为应用市场搜索「Honya」，从应用详情页安装。若项目提供公开测试链接，可用鸿蒙设备的系统浏览器打开链接并按页面提示安装。[华为公开测试安装说明](https://developer.huawei.com/consumer/cn/doc/app/agc-help-publictest-user-test-0000002259136298/)
- **发布文件**　`.app` 是提交给华为开发者中心的 App Pack。华为对其中的 HAP 重签名后，通过受信任的渠道分发到设备。版本和构建产物见 [GitHub Releases](https://github.com/Twfun/Honya/releases)。[华为签名与分发说明](https://developer.huawei.com/consumer/cn/doc/app/agc-help-releasefaq-0000001110342644/)

### 在自己的真机上调试

1. 用安装了 HarmonyOS SDK 26.0.0 的 DevEco Studio 打开本仓库。
2. 在手机或平板开启开发者选项和 USB 调试，连接电脑并在设备上确认授权。
3. 在 DevEco Studio 为该设备配置调试签名，选中设备并运行 `entry` 模块。已有与目标设备匹配的调试 HAP 时，可以用 `hdc install <文件路径>` 安装。[华为调试签名说明](https://developer.huawei.com/consumer/cn/doc/hmscore-guides/harmonyos-config-app-signing-0000001252142197/)

## 主要功能

- **书架**　按分类管理作品，使用筛选和排序查找漫画，查看阅读历史、进度和章节书签。
- **阅读器**　支持左右翻页、纵向单页、双页和条漫模式，可调整阅读设置与主题。
- **本地漫画**　支持导入 CBZ、EPUB 和本地图片文件夹。
- **图源**　支持订阅规则仓库、导入本地规则、跨图源搜索和下载章节。
- **备份**　支持创建与恢复 `.tachibk` 备份，以及导出书架 CSV。

## 开始使用

1. **阅读本地作品**　在「更多 → 数据与存储 → 本地漫画」导入漫画归档或选择本地图片。
2. **添加在线图源**　在「浏览 → 规则仓库 → 添加规则仓库」粘贴 [Honya 图源规则仓库的订阅地址](https://raw.githubusercontent.com/Twfun/mihon-for-harmonyos-extebd/main/index.json)。同步后安装所需图源。[图源规则仓库](https://github.com/Twfun/mihon-for-harmonyos-extebd)
3. **迁移书架**　在「更多 → 数据与存储 → 还原备份」选取 `.tachibk` 文件，核对预览后还原。

0.1.3 的应用包名为 `com.twfun.honya`。从旧包名迁移时，先在旧版创建 `.tachibk` 备份，安装 Honya 后再还原。

## 问题反馈

提交问题时请附上 Honya 版本、系统版本、设备型号和复现步骤。[GitHub Issues](https://github.com/Twfun/Honya/issues)

## 上游与许可证

感谢 [Mihon](https://github.com/mihonapp/mihon) 项目及其贡献者。本项目使用 [Apache License 2.0](LICENSE)。
