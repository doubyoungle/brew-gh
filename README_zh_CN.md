<div align="center">

# brew-gh

用 aria2 并行下载 Homebrew 软件包，GitHub 文件走 GH-Proxy，官网文件使用厂商原始地址。

[English](README.md) · **简体中文**

</div>

即使已经配置 Homebrew 镜像，下载 Mac 应用仍可能很慢。安装、重装、升级和单独下载时，`brew-gh` 会把符合条件的 GitHub 和官网文件放入同一队列。官网链接直接请求厂商或其 CDN，不添加 GH-Proxy 前缀。

`brew-gh` 会先对照 Homebrew 提供的 SHA-256 校验下载文件，再写入 Homebrew 缓存。安装、依赖解析和升级仍由 Homebrew 执行。脚本不修改 Homebrew 源码、配方或 Cask 清单。

## 快速开始

面向 macOS 和 Bash，依赖 Homebrew、Git、`jq`、`curl` 和 `shasum`。使用前先确认这些命令在当前终端可用。如果缺少 `jq`，可先执行 `brew install jq`。

如需并行下载，可执行 `brew install aria2` 安装 [aria2](https://aria2.github.io/)。**脚本默认优先调用 `aria2c`，找不到时自动使用 `curl`。** 已有的 zsh 别名无需修改。

```sh
git clone https://github.com/doubyoungle/brew-gh.git
cd brew-gh
./brew-gh --help
./brew-gh fetch --cask rectangle
```

最后一条命令只下载，不安装。首次下载时可以看到镜像地址。再次执行时，如果文件仍在缓存中且校验通过，脚本会直接复用。

确认可用后，将脚本安装到用户目录。若已有同名文件，先检查是否需要备份。

```sh
mkdir -p "$HOME/.local/bin"
install -m 755 ./brew-gh "$HOME/.local/bin/brew-gh"
```

如果 `~/.local/bin` 不在 `PATH` 中，可以直接使用下面的 zsh 别名，或通过 `"$HOME/.local/bin/brew-gh"` 调用。安装后的脚本可以独立运行。

## 在 zsh 中保留原来的用法

可选。检查已有别名后，把下面这段加入 `~/.zshrc`，新开一个终端即可。

```zsh
# >>> brew-gh >>>
if [[ -x "$HOME/.local/bin/brew-gh" ]]; then
  alias brew-gh='"$HOME/.local/bin/brew-gh"'
  alias brew='brew-gh --wrap'
  alias brew-native='command \brew'
fi
# <<< brew-gh <<<
```

| 命令 | GitHub 文件 | Formula 预编译包（Bottle） |
| --- | --- | --- |
| `brew`（启用别名后） | 对符合条件的文件使用 GH-Proxy | 保留环境变量中已有的镜像，未设置时使用 GH-Proxy 的 GHCR 镜像 |
| `brew-gh` | 同上 | 对普通 Formula 操作使用 GH-Proxy 的 GHCR 镜像 |
| `brew-native` | 由 Homebrew 处理 | 由 Homebrew 处理 |

`--wrap` 检查当前环境中的 `HOMEBREW_BOTTLE_DOMAIN` 和 `HOMEBREW_ARTIFACT_DOMAIN`。只在 `brew.env` 中配置的变量可能无法提前被脚本识别。显式指定 `--cask` 时脚本不会切换 Bottle 镜像。

别名只影响加载了它们的交互式 zsh。其他脚本或图形应用直接启动的 Homebrew 不受影响。

## 常用命令

如果已经配置了 zsh 别名，日常继续用 `brew` 即可保留已有的预编译包镜像。想使用上表中的 GHCR 镜像时，可以将命令中的 `brew` 换成 `brew-gh`。

```sh
brew upgrade --dry-run
brew upgrade --cask --greedy
brew install --cask rectangle
```

### 直接调用脚本

```sh
# 只预览升级计划，不通过脚本预下载
brew-gh upgrade --dry-run

# 批量升级，或只升级特定软件
brew-gh upgrade
brew-gh upgrade --cask --greedy
brew-gh upgrade --formula
brew-gh upgrade wget rectangle

# 安装、重装和仅下载
brew-gh install wget rectangle
brew-gh reinstall --cask rectangle
brew-gh fetch --cask rectangle
```

`--greedy` 会让 Homebrew 也检查标记为自动更新或版本为 `latest` 的应用。脚本会跳过升级清单中已锁定的软件。若关闭了 Homebrew 自动更新，可先执行 `brew update` 刷新索引。像 `update`、`search`、`info` 这样的其他子命令会原样转发。

## 并行下载

脚本将符合条件的 GitHub 和官网文件放入同一个 aria2 下载队列，跳过已有有效缓存的文件。默认**最多同时下载 3 个文件，每个文件最多使用 4 条连接**。文件较小或服务器不支持分段请求时，实际连接数可能更少。除非使用 `--quiet`，下载时目标域名旁会显示所选下载器。

| 环境变量 | 默认值 | 作用 |
| --- | --- | --- |
| `BREW_GH_DOWNLOADER` | `auto` | `auto` 和 `aria2` 都优先使用 `PATH` 中的 `aria2c`。设为 `curl` 可强制使用 curl 逐个下载。 |
| `BREW_GH_CONCURRENCY` | `3` | aria2 同时下载的文件数上限，范围 1–16 |
| `BREW_GH_CONNECTIONS` | `4` | aria2 单个文件的连接数上限，范围 1–16 |
| `BREW_GH_VENDOR` | `1` | 设为 `0` 可将官网文件交回 Homebrew 下载，保留 GitHub 加速。 |

```sh
# 本次升级最多同时下载两个文件，每个文件最多使用四条连接
BREW_GH_CONCURRENCY=2 BREW_GH_CONNECTIONS=4 brew-gh upgrade --cask

# 仅本次下载使用 curl
BREW_GH_DOWNLOADER=curl brew-gh fetch --cask rectangle

# 用 aria2 从官网下载，或仅在本次升级中将官网文件交回 Homebrew
brew-gh fetch --cask appcleaner
BREW_GH_VENDOR=0 brew-gh upgrade --cask
```

这些设置只影响 `brew-gh` 预下载的文件。预编译包和元数据仍由 Homebrew 下载。脚本调用 aria2 时会忽略个人配置文件和 netrc 凭据文件。无论使用哪个下载器，文件都必须通过同样的 SHA-256 校验。

如果在下载期间按 Ctrl+C，脚本会停止，不再执行后续安装或升级。若 aria2 生成了记录下载进度的控制文件，脚本会将它和未完成的文件保存在 `$(brew --cache)/brew-gh/`。重新运行命令时，若下载地址和校验值相同，脚本会尝试断点续传。能否续传取决于服务器支持。

### 更换 GitHub 文件镜像

默认前缀为 `https://gh-proxy.org`。自定义服务需要接受「镜像前缀 + 斜杠 + 完整 HTTPS 原始地址」这种链接格式。将示例域名替换为你信任的服务。

```sh
BREW_GH_MIRROR=https://mirror.example.org brew-gh fetch --cask rectangle
```

这个变量只控制 GitHub 文件的下载前缀。预编译包使用单独的容器仓库路径 `https://gh-proxy.org/v2/docker/ghcr.io`，不随此变量变化。

## 下载范围与失败处理

- **公开文件**。脚本通过 `brew info --json=v2` 读取官方 `homebrew/cask` 和 `homebrew/core` 的元数据，只预下载具有固定 SHA-256 的文件。匹配的 GitHub Releases、源码归档和 Raw 文件使用镜像，符合条件的官网 HTTPS 文件使用配方中的原始地址。
- **依赖**。支持递归检查清单中声明的 Cask 依赖。Formula 的预编译依赖由 Homebrew 按选定镜像下载。动态生成的资源、额外补丁和所有构建依赖不保证覆盖。
- **透传**。第三方 Tap、明文 HTTP 链接、带凭据或查询参数的地址、需要自定义认证头的文件，以及缺少固定校验值（`no_check`）的 Cask 交给 Homebrew。部分参数（如 `--HEAD`、`--all-platforms` 和 `fetch --force`）会跳过脚本的预下载流程。
- **下载失败**。aria2 未完成的文件会单独通过 curl 重试同一官网或镜像地址。若 curl 也失败，则交给 Homebrew 处理，可能访问原站。脚本主动设置 GHCR 镜像时会禁止自动回退。需要使用原有线路时可执行 `brew-native`，或直接调用 Homebrew 的可执行文件。
- **校验失败**。脚本会终止当前操作，不会覆盖校验失败的已有缓存。请先核对软件版本、下载来源和 Homebrew 元数据。
- **信任边界**。镜像服务可以看到所请求的公开 URL。请选用可信服务。文件校验依赖 Homebrew 元数据，无法替代对软件发布者的信任。

脚本会在 Homebrew 的最终安装确认前预下载部分文件。若只想了解升级范围，请用 `--dry-run`。缓存命名依赖 Homebrew 的实现，版本变动可能导致重复下载。

## 测试

在克隆的仓库中运行以下命令，无需先安装脚本。

```sh
/bin/bash -n brew-gh
/bin/bash tests/upgrade.sh
```

离线测试使用临时目录和模拟的 `brew`、`aria2c`、`curl`，覆盖有无 aria2 时的下载器选择、并发限制、中断续传、单文件回退、混合升级、缓存复用、依赖去重、校验失败和参数转发。不会联网或实际安装软件。

## 更新与卸载

更新时在仓库目录执行 `git pull --ff-only`，检查变更后重新运行上面的 `install` 命令。卸载时，从 `~/.zshrc` 删除上述别名块，移除 `~/.local/bin/brew-gh`，然后新开终端。Homebrew 和已安装的软件会保留。

## 相关项目

- [Homebrew](https://brew.sh/) 和 [命令手册](https://docs.brew.sh/Manpage)
- [GH-Proxy](https://gh-proxy.org/)
- [abgox/scoop-tools](https://gitee.com/abgox/scoop-tools)，安装和更新时使用镜像的思路来源
