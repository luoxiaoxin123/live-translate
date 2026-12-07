# Live Translate (Windows)

See [README.md](../README.md) ([中文](../README.zh-CN.md)) for documentation and downloads.

```powershell
dotnet test tests/LiveTranslate.Tests/LiveTranslate.Tests.csproj
dotnet build src/LiveTranslate.App/LiveTranslate.App.csproj -c Debug -p:Platform=x64
pwsh -File tools\pack.ps1 -Version 0.5.0
```
