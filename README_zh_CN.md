<div align="center">

# brew-gh

用 GH-Proxy 加速 Homebrew 从 GitHub 下载应用和源码。

[English](README.md) · **简体中文**

</div>

即使已经配置 Homebrew 镜像，从 GitHub Releases 下载 Mac 应用仍可能很慢。`brew-gh` 可以在安装、重装、批量升级和单独下载时加速这些文件。

`brew-gh` 会先对照 Homebrew 提供的 SHA-256 校验下载文件，再写入 Homebrew 缓存。安装、依赖解析和升级仍由 Homebrew 执行。脚本不修改 Homebrew 源码、配方或 Cask 清单。

## 快速开始

面向 macOS 和 Bash，依赖 Homebrew、Git、`jq`、`curl` 和 `shasum`。使用前先确认这些命令在当前终端可用。如果缺少 `jq`，可先执行 `brew install jq`。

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

### 更换 GitHub 文件镜像

默认前缀为 `https://gh-proxy.org`。自定义服务需要接受「镜像前缀 + 斜杠 + 完整 HTTPS 原始地址」这种链接格式。将示例域名替换为你信任的服务。

```sh
BREW_GH_MIRROR=https://mirror.example.org brew-gh fetch --cask rectangle
```

这个变量只控制 GitHub 文件的下载前缀。预编译包使用单独的容器仓库路径 `https://gh-proxy.org/v2/docker/ghcr.io`，不随此变量变化。

## 下载范围与失败处理

- **公开文件**。脚本根据 `brew info --json=v2` 读取官方 `homebrew/cask` 和 `homebrew/core` 的元数据，匹配 GitHub Releases、源码归档及 `raw.githubusercontent.com` 文件。只有具备固定 SHA-256 的匹配文件才会预下载。
- **依赖**。支持递归检查清单中声明的 Cask 依赖。Formula 的预编译依赖由 Homebrew 按选定镜像下载。动态生成的资源、额外补丁和所有构建依赖不保证覆盖。
- **透传**。第三方 Tap、厂商站点、带查询参数或需自定义认证头的文件，以及缺少固定校验值的 Cask 都交给 Homebrew。部分参数（如 `--HEAD`、`--all-platforms` 和 `fetch --force`）会跳过脚本的预下载流程。
- **镜像不可用**。普通文件下载失败时，脚本会提示并交给 Homebrew 处理，可能访问原站。脚本主动设置 GHCR 镜像时会禁止自动回退。需要使用原有线路时可执行 `brew-native`，或直接调用 Homebrew 的可执行文件。
- **校验失败**。脚本会终止当前操作，不会覆盖校验失败的已有缓存。请先核对软件版本、下载来源和 Homebrew 元数据。
- **信任边界**。镜像服务可以看到所请求的公开 URL。请选用可信服务。文件校验依赖 Homebrew 元数据，无法替代对软件发布者的信任。

脚本会在 Homebrew 的最终安装确认前预下载部分文件。若只想了解升级范围，请用 `--dry-run`。缓存命名依赖 Homebrew 的实现，版本变动可能导致重复下载。

## 测试

在克隆的仓库中运行以下命令，无需先安装脚本。

```sh
/bin/bash -n brew-gh
/bin/bash tests/upgrade.sh
```

测试使用临时目录和模拟的 `brew`、`curl`，覆盖混合升级、缓存复用、依赖去重、镜像故障、校验失败和参数转发。不会联网或实际安装软件。

## 更新与卸载

更新时在仓库目录执行 `git pull --ff-only`，检查变更后重新运行上面的 `install` 命令。卸载时，从 `~/.zshrc` 删除上述别名块，移除 `~/.local/bin/brew-gh`，然后新开终端。Homebrew 和已安装的软件会保留。

## 相关项目

- [Homebrew](https://brew.sh/) 和 [命令手册](https://docs.brew.sh/Manpage)
- [GH-Proxy](https://gh-proxy.org/)
- [abgox/scoop-tools](https://gitee.com/abgox/scoop-tools)，安装和更新时使用镜像的思路来源
