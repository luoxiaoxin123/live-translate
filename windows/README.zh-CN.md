# 实时翻译（Live Translate for Windows）

[English](README.md) · [主文档（Android / HarmonyOS 7 / Windows）](../README.zh-CN.md)

Windows 桌面版（.NET 10 + 原生 WinUI 3 / Fluent 2）已保留完整提交历史合入本三端统一仓库。完整功能说明、提示词编写指南与发行版下载请查看根目录 [README.zh-CN.md](../README.zh-CN.md)（已同步 `gemini-4-live-translate`、提示词与 20 个预设、2,000+ 预设音色库与现场试听、悬浮窗点击穿透锁定与 0%–100% 背景不透明度）。

## 快速构建

需要 [.NET 10 SDK](https://dotnet.microsoft.com/download)（如需打包安装程序还需 [Inno Setup 6](https://jrsoftware.org/isinfo.php)）：

```powershell
dotnet test tests/LiveTranslate.Tests/LiveTranslate.Tests.csproj
dotnet build src/LiveTranslate.App/LiveTranslate.App.csproj -c Debug -p:Platform=x64

# 运行
.\src\LiveTranslate.App\bin\x64\Debug\net10.0-windows10.0.26100.0\win-x64\LiveTranslate.exe

# 打包安装程序与便携 zip
pwsh -File tools\pack.ps1 -Version 0.5.0
```
