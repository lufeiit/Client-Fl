# 站点图标素材目录（lufei / 路飞Cloud）——唯一站点图标源

本目录为站点 `lufei` 的**唯一图标素材库**（合并自 assets_source/icons 与 sparkle 站点素材）：

- `icon.png`（1024，Linux 桌面图标 + 应用内/运行时图标）
- `app_icon.ico` → 已并入 `icon.ico`（Windows 程序图标）
- `app_icon_16/32/64/128/256/512/1024.png`（macOS AppIcon 各尺寸；1024 与 `site.png` 同）
- `icon.icns`（macOS 原生多尺寸）、`icon-runtime.png`（512）、`iconTemplate.png`（32）、`installerIcon.ico`、`site.png`（sparkle 站点大图）

打包流程（读取 `site_brands.yaml`）：

```bash
bash scripts/brand.sh lufei --apply   # 生成各平台静态品牌名
```

说明：本目录是打包期素材源；运行时 logo 由远程 oss-config 的 `logo` 字段下发。
