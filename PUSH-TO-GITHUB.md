# 推到 GitHub 并让 Actions 出 deb

目标仓库：`https://github.com/allantopwisdom-cell/SwapFix`（当前只有 1 个 commit、空 README）

## 路线 A：本机 git（最快的三条命令）

```sh
cd swapfix-0.9.0
git init -b main
git add .
git commit -m "SwapFix 0.9.0: iPhone15,2 / iOS 16.5 / rootHide adaptation"
git remote add origin https://github.com/allantopwisdom-cell/SwapFix.git
git push -u origin main --force
```

HTTPS 推送会要用户名 + **Personal Access Token**（GitHub 已不允许密码）：

```sh
# 只在你自己的机器上执行，token 用 repo 权限即可
git remote set-url origin https://<你的用户名>:<TOKEN>@github.com/allantopwisdom-cell/SwapFix.git
git push -u origin main --force
# 推完把 token 从 remote 里抹掉
git remote set-url origin https://github.com/allantopwisdom-cell/SwapFix.git
```

SSH 路线：

```sh
git remote set-url origin git@github.com:allantopwisdom-cell/SwapFix.git
git push -u origin main --force
```

`gh` 路线（自动建仓 + 推）：

```sh
gh auth login
gh repo view allantopwisdom-cell/SwapFix >/dev/null 2>&1 || gh repo create allantopwisdom-cell/SwapFix --public
git push -u origin main --force
```

## 路线 B：网页拖文件（不想碰 git）

1. 解压 zip
2. 打开 `https://github.com/allantopwisdom-cell/SwapFix`
3. Add file → Upload files → 把解压出来的**所有内容**拖进去（含隐藏的 `.github/` 目录）
4. Commit

注意：网页上传会丢 `.github/` 之外的隐藏文件没关系，但 **`.github/workflows/` 必须在**，否则 Actions 里看不到工作流。

## 路线 C：我给你的 bundle

```sh
git clone SwapFix-0.9.0.bundle SwapFix
cd SwapFix
git remote set-url origin https://github.com/allantopwisdom-cell/SwapFix.git
git push -u origin main --force
```

## 推完怎么出 deb

1. 仓库 → **Actions** → 左侧 `build-deb` → 右侧 `Run workflow`（分支选 `main`）
2. 等 3~6 分钟（首次要装 ldid/dpkg）
3. 该次运行页面底部 **Artifacts** → 下载 `SwapFix-deb`
4. 解压得到 `com.gavin.swapfix_0.9.0_iphoneos-arm64.deb`

工作流内部顺序：装工具链 → `sh tests/run_all.sh`（46+13+74 项自检）→ `./build.sh`
（clang 编译 → ldid 签名 → layout → dpkg-deb）→ `scripts/verify-deb.sh`（结构/脚本/架构/签名）
→ 上传产物。任何一步失败都会停在对应步骤并在日志里给出原因。

## 装到设备

```sh
sh scripts/verify-deb.sh com.gavin.swapfix_0.9.0_iphoneos-arm64.deb
scp com.gavin.swapfix_0.9.0_iphoneos-arm64.deb root@iphone:/var/mobile/
ssh root@iphone 'sh /var/mobile/install-device.sh /var/mobile/com.gavin.swapfix_0.9.0_iphoneos-arm64.deb'
```

最后一个脚本会打印 `内核变量命中 n/12` 并直接给结论。
