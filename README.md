# Honya

Honya 是基于 [Mihon](https://github.com/mihonapp/mihon) 二次开发的鸿蒙原生漫画阅读器，使用 ArkTS 和 ArkUI 实现，支持 HarmonyOS 手机和平板。

你可以把本地漫画和通过图源收藏的作品放在同一个书架上，按分类整理，下载章节离线阅读，下次打开时从上次读到的页面继续。

[下载最新版本](https://github.com/Twfun/Honya/releases/latest) · [查看历史版本](https://github.com/Twfun/Honya/releases) · [反馈问题](https://github.com/Twfun/Honya/issues)

## 主要功能

- **书架与更新**　分类整理、筛选和排序，支持下拉检查章节更新。
- **阅读器**　支持横向单页、纵向单页、双页和条漫模式，可调整翻页方向、缩放与滤镜。
- **进度管理**　保存阅读位置、历史记录和章节书签，也可开启无痕阅读。
- **图源与下载**　支持规则仓库订阅、本地规则导入、跨图源搜索和章节下载。
- **外观与隐私**　支持浅色、深色和纯黑背景，提供多套主题和应用锁。
- **备份与迁移**　可手动或定时创建 `.tachibk` 备份，支持还原备份和导出书架 CSV。

## 开始使用

需要 HarmonyOS 7.0（API 26）及以上版本。在 [Releases](https://github.com/Twfun/Honya/releases/latest) 下载 `.hap` 安装包。如果需要 `.app` 文件，请下载并解压 `-app.zip`。

| 想做什么 | 操作路径 |
| --- | --- |
| 导入本地漫画 | 更多 → 数据与存储 → 本地漫画，选择 CBZ、单图页 EPUB 或本地图片 |
| 体验示范图源 | 浏览 → 规则仓库，导入《小辣椒与萝卜头》（Pepper & Carrot）示范源 |
| 添加自己的图源 | 浏览 → 规则仓库，添加 HTTPS 订阅地址或导入本地 JSON 规则 |
| 继续阅读 | 在历史记录中打开作品，或在漫画详情页点击「继续阅读」 |
| 迁移书架 | 更多 → 数据与存储 → 还原备份，选择 `.tachibk` 文件并核对预览 |

本地导入的漫画原文件不包含在 `.tachibk` 备份中。更换设备时，请另外保存原文件。

## 上游与许可证

感谢 [Mihon](https://github.com/mihonapp/mihon) 项目及其贡献者。Honya 采用 [Apache License 2.0](LICENSE)。
