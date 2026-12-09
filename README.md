# NoctraCompat (iOS 16.0+ 兼容层动态库)

通过 GitHub Actions 的 `macos-15`（内置 Xcode）编译原生 `arm64-apple-ios16.0` Swift/SwiftUI/Observation 兼容库 `libiOS16Compat.dylib`，供本地 Windows D 盘的 `patch_ipa.py` 注入到 `Noctra 2.0.0`（或其他需要类似 iOS 17+ API 降级适配的已砸壳 IPA）中。

## 使用步骤

1. 在 GitHub 上新建一个仓库（公开或私有均可，例如 `NoctraCompat`）。
2. 在本目录（`D:\develop\ios\NoctraCompat`）推送代码到该仓库的 `main` 分支：
   ```powershell
   git init -b main
   git add .
   git commit -m "init NoctraCompat for iOS 16.0+"
   git remote add origin https://github.com/<你的用户名>/<仓库名>.git
   git push -u origin main
   ```
3. 打开 GitHub 仓库的 **Actions** 页面，等待 `Build libiOS16Compat.dylib` 完成（约 1~2 分钟）。
4. 下载产物 `libiOS16Compat-ios16-arm64.zip`，解压得到 `libiOS16Compat.dylib` 和 `alias_report.txt` 到 `D:\develop\ios\output\`。
5. 把 `alias_report.txt` 发给我核对（若有极少数未自动匹配的符号我们秒调到 100% 真实现），然后直接在本机 D 盘运行一键注入打包：
   ```powershell
   python D:\develop\ios\tools\patch_ipa.py --ipa D:\develop\ios\ipa\Noctra_2.0.0_decrypted.ipa --dylib D:\develop\ios\output\libiOS16Compat.dylib
   ```
   即可在 `D:\develop\ios\output\` 生成可用于巨魔（TrollStore）、LiveContainer 或自签安装的最终 IPA！
