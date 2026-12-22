# SkillStrike Check

A small Windows tool for a simulator PC. It shows why SkillStrike is not in the FS Golf menu.

The tool only reads. It changes nothing on the PC. The tool itself sends no data and makes no
internet connection.

## Start it

First start FS Golf one time and wait for the main menu. You can close FS Golf after that.
Then use one of these two ways.

### One line

Open the Windows Start menu, type `cmd`, press Enter, and paste this line:

```
powershell -NoProfile -ExecutionPolicy Bypass -Command "[Net.ServicePointManager]::SecurityProtocol='Tls12'; iex (irm 'https://raw.githubusercontent.com/EvenPlay/evenplay-user-toolkit/main/skillstrike-check/SkillStrikeCheck.cmd')"
```

The line downloads the tool from this repository and starts it. It installs nothing.

### Download and double-click

1. [Download SkillStrikeCheck.cmd](https://github.com/EvenPlay/evenplay-user-toolkit/releases/latest/download/SkillStrikeCheck.cmd).
2. Double-click the file.
3. If Windows shows "Windows protected your PC", select **More info**, then **Run anyway**.

Use the Windows user that runs FS Golf. FS Golf keeps its setting and its logs for each Windows
user.

## Read the result

The top of the window shows the result in one sentence. Below it, each item is marked OK,
PROBLEM, CHECK, INFO or UNKNOWN. An item with a problem has a "What to do" box.

To send the result to support, select **Copy report** and paste the text into an email or a chat.

After you correct a problem, restart FS Golf, wait for the main menu, and select **Check again**.

| Result | Meaning | What to do |
| --- | --- | --- |
| SkillStrike setting is OFF | The setting on this PC hides SkillStrike. | Ask support to turn SkillStrike on. Restart FS Golf. |
| No sim owner was signed in | FS Golf started with no sim owner in FS Launcher, or with no connection to FS Launcher. | Sign in the sim owner in FS Launcher. Start FS Golf from FS Launcher. |
| The server reports that SkillStrike is not available at the location | The server records put this simulator in a place where SkillStrike is not offered. | If the recorded location is wrong, send the report to support. |
| The server does not know this simulator | The simulator is not registered. | Send the report to support. |
| The IP location check found this PC in a place where SkillStrike is not available | No sim owner was signed in, and FS Golf found the internet address of the PC in a place where SkillStrike is not offered. | Sign in the sim owner. A VPN or the internet provider can also give a wrong location. |
| FS Golf had no internet connection at start | FS Golf cannot do its checks with no internet. | Connect the PC to the internet. Restart FS Golf. |

## What the tool reads

FS Golf decides one time, when it starts, if the menu shows SkillStrike. The tool reads what
FS Golf wrote about that decision.

| What | Where |
| --- | --- |
| The SkillStrike setting | The Windows registry value `SS_Enabled` under `HKEY_CURRENT_USER\Software\Full Swing\FS Golf` |
| The last start of FS Golf | The newest log file in `%LOCALAPPDATA%Low\Full Swing\FS Golf\Log` |

The tool reports the last start of FS Golf. It cannot see a change that you made after that
start. Restart FS Golf first, then check again.

The report from **Copy report** holds the name of the PC and the name of the Windows user. It
does not hold the internet address of the PC.

## Other ways to use it

To print the report as text, with no window:

```
set SSC_TEXT=1
SkillStrikeCheck.cmd
```

To read a log file from a different PC, set `SSC_LOG_FILE` to the path of the file before you
start the tool. The setting row then still shows the PC that the tool runs on.

## Requirements

Windows 10 or Windows 11. Nothing to install. The tool uses Windows PowerShell 5.1 and the
.NET Framework, and both are part of Windows.

## For developers

`SkillStrikeCheck.cmd` is one file with two parts. The first lines are a `cmd` launcher. The
remainder is a PowerShell program with a WPF window. Keep the file plain ASCII with CRLF line
ends and no byte order mark. `.gitattributes` stops git from changing the line ends.

The tool finds its facts in the text of the FS Golf log. If FS Golf changes those log lines,
the tool must change too.
