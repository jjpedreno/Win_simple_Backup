# Backup Script (PowerShell)

Files added:
- `backup.ps1` - PowerShell script to compress/backup folders, rotate old backups, supports dry-run and debug.
- `backup-config.yaml` - Example configuration file.

Quick usage:

Open PowerShell and run:

```powershell
# Dry run (shows actions without making changes)
.\backup.ps1 -ConfigPath .\backup-config.yaml -DaysToKeep 14 -DryRun -DebugMode

# Actual run
.\backup.ps1 -ConfigPath .\backup-config.yaml -DaysToKeep 30
```

Config format (YAML):

**For some reasons, some errors are thrown when using simple quotations, use double quotations in the config file!**

```yaml
destination_folder: "C:\Backup"
folders:
  - prefix: "notepadplusplus"
    folder: "C:\Users\<YourUser>\AppData\Local\notepadplusplus"
  - prefix: "anotherfolder"
    folder: "C:\anotherfolder"
```

Notes:
- The script prefers YAML but accepts JSON (use `.json`).
- For YAML parsing, if `ConvertFrom-Yaml` is available (PowerShell 7 or `powershell-yaml` module), it will be used; otherwise the script uses a small fallback parser for the limited structure above.
- The created archives are named `Backup_<PREFIX>_<YYYYMMDD>.zip` and placed in `destination_folder`.
- A log file `backup.log` is appended inside the destination folder.
- `-DryRun` will only show what would happen without creating or deleting files.
- `-DebugMode` prints extra traces to the console.

If you want 7z instead of ZIP, install 7-Zip and modify the script to call the 7z CLI accordingly.

## Task Scheduler (Run Periodically)

You can run the script automatically using Windows Task Scheduler. Two methods are provided: GUI (Task Scheduler) and command-line (`schtasks`).

Important notes before scheduling:
- Use the full absolute paths for the script and config file (no relative paths).
- If your path contains spaces, wrap it in double quotes.
- To avoid Execution Policy issues, use `-ExecutionPolicy Bypass` when calling PowerShell in the scheduled action.

1) Create via Task Scheduler GUI

- Open **Task Scheduler** (search in Start).
- Click **Create Task...** (not "Create Basic Task") to get full options.
- On the **General** tab:
  - Give it a name, e.g. `SimpleBackup`.
  - Choose **Run whether user is logged on or not** if you want it to run unattended.
  - Check **Run with highest privileges** if your script touches protected locations.
- On the **Triggers** tab: click **New...** and choose the schedule (Daily, Weekly, At log on, etc.) and start time.
- On the **Actions** tab: click **New...** and set:
  - **Action**: Start a program
  - **Program/script**: `powershell.exe`
  - **Add arguments (optional)**: `-NoProfile -ExecutionPolicy Bypass -File "D:\Google_Drive\Mi unidad\Code\Win_simpe_Backup\backup.ps1" -ConfigPath "D:\Google_Drive\Mi unidad\Code\Win_simpe_Backup\backup-config.yaml" -DaysToKeep 30`
  - **Start in (optional)**: `D:\Google_Drive\Mi unidad\Code\Win_simpe_Backup`
- Click **OK**, provide credentials if asked, and save the task.

2) Create via `schtasks` (command-line)

Open an elevated (Administrator) PowerShell or cmd and run a command like this to create a daily task at 02:00 AM:

```powershell
schtasks /Create /SC DAILY /TN "SimpleBackup" /TR "powershell.exe -NoProfile -ExecutionPolicy Bypass -File \"D:\\Google_Drive\\Mi unidad\\Code\\Win_simpe_Backup\\backup.ps1\" -ConfigPath \"D:\\Google_Drive\\Mi unidad\\Code\\Win_simpe_Backup\\backup-config.yaml\" -DaysToKeep 30" /ST 02:00 /F
```

Notes on the `schtasks` example:
- `/SC DAILY` sets a daily schedule; change to `/SC WEEKLY` or `/SC HOURLY` as needed.
- `/TN` is the task name.
- The `-TR` string is the command the scheduler runs—ensure inner quotes are escaped as shown.
- Add `/RU "SYSTEM"` to run as the SYSTEM account, or `/RU "YourUserName" /RP "YourPassword"` to run as a specific user (storing a password in plain text is not recommended).

Run the task manually to test:

```powershell
# Start the scheduled task by name
schtasks /Run /TN "SimpleBackup"

# Or run the script directly for testing
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "D:\Google_Drive\Mi unidad\Code\Win_simpe_Backup\backup.ps1" -ConfigPath "D:\Google_Drive\Mi unidad\Code\Win_simpe_Backup\backup-config.yaml" -DaysToKeep 2 -DebugMode
```

If you want, I added a small `.ps1` wrapper that sets the working directory and invokes the script with correct arguments to make the scheduled action simpler (point Task Scheduler to the wrapper).

### Using the provided wrapper

I added `run-backup-wrapper.ps1` to this folder. It accepts the same key options but is easier to call from Task Scheduler because it sets paths using the wrapper's location.

Example Task Scheduler **Action** pointing to the wrapper:

- **Program/script**: `powershell.exe`
- **Add arguments (optional)**: `-NoProfile -ExecutionPolicy Bypass -File "D:\Google_Drive\Mi unidad\Code\Win_simpe_Backup\run-backup-wrapper.ps1" -DaysToKeep 30`
- **Start in (optional)**: `D:\Google_Drive\Mi unidad\Code\Win_simpe_Backup`

You can also pass `-DryRun` or `-DebugMode` to the wrapper via the `-File` arguments.
