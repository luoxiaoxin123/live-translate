# 实时翻译（Windows）

完整说明与下载见 [README.zh-CN.md](../README.zh-CN.md)（[English](../README.md)）。

```powershell
dotnet test tests/LiveTranslate.Tests/LiveTranslate.Tests.csproj
dotnet build src/LiveTranslate.App/LiveTranslate.App.csproj -c Debug -p:Platform=x64
pwsh -File tools\pack.ps1 -Version 0.5.0
```
