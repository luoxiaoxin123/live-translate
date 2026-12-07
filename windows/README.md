# Live Translate for Windows

[简体中文](README.zh-CN.md) · [Main README (Android / HarmonyOS 7 / Windows)](../README.md)

The Windows desktop edition (.NET 10 + native WinUI 3 / Fluent 2) has been merged into this unified monorepo with full git history. See the root [README.md](../README.md) for full documentation, prompt templates, and release downloads (`gemini-4-live-translate`, prompt & presets, 2,000+ preset voice library + audition, click-through overlay lock, and 0%–100% background opacity).

## Quick build

Requires [.NET 10 SDK](https://dotnet.microsoft.com/download) (and optional [Inno Setup 6](https://jrsoftware.org/isinfo.php) for installer packaging):

```powershell
dotnet test tests/LiveTranslate.Tests/LiveTranslate.Tests.csproj
dotnet build src/LiveTranslate.App/LiveTranslate.App.csproj -c Debug -p:Platform=x64

# Run
.\src\LiveTranslate.App\bin\x64\Debug\net10.0-windows10.0.26100.0\win-x64\LiveTranslate.exe

# Package installer + portable zip
pwsh -File tools\pack.ps1 -Version 0.5.0
```
