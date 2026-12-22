# Evenplay user toolkit

Small tools from Evenplay for people who run a simulator PC.

| Tool | What it does |
| --- | --- |
| [SkillStrike Check](skillstrike-check/README.md) | Shows why SkillStrike is not in the FS Golf menu. |

## SkillStrike Check, quick start

Open the Windows Start menu, type `cmd`, press Enter, and paste this line:

```
powershell -NoProfile -ExecutionPolicy Bypass -Command "[Net.ServicePointManager]::SecurityProtocol='Tls12'; iex (irm 'https://raw.githubusercontent.com/EvenPlay/evenplay-user-toolkit/main/skillstrike-check/SkillStrikeCheck.cmd')"
```

Or [download SkillStrikeCheck.cmd](https://github.com/EvenPlay/evenplay-user-toolkit/releases/latest/download/SkillStrikeCheck.cmd)
and double-click it.

The tool only reads. It changes nothing on the PC. More: [skillstrike-check/README.md](skillstrike-check/README.md).
