import Foundation

extension SkillInstaller {
    /// Teaches the agent to turn "do this at that time" into a scheduled task of the project (`tly cron`).
    /// If the `tly cron` CLI changes, change this text: Settings then offers "Update Skill".
    static let schedule = SkillInstaller(name: "terminaly-schedule", content: #"""
    ---
    name: terminaly-schedule
    description: Schedule work in Terminaly to run later or repeatedly - a task that starts an agent or a command in this project at a given time. Use when the user asks to do something at a certain time, tomorrow, in N minutes or hours, every day, week or hour ("cada mañana", "programa", "recuérdame", "a las 9"), or asks what is scheduled or to pause, resume, run or delete it, and you are running inside Terminaly (TERMINALY_SESSION_ID is set).
    ---

    # Terminaly scheduled tasks

    A scheduled task belongs to a project. At its time Terminaly starts a session in the project's
    folder that runs a command, usually an agent with a prompt. The person sees every task in the
    project (clock next to its name, or its menu → Scheduled Tasks…), reads its purpose there, and
    can turn it off, run it now or delete it. You create and manage tasks with `tly cron`.

    First check that it can work:

    ```sh
    [ -n "$TERMINALY_SESSION_ID" ] && command -v tly
    ```

    If the variable is empty you are not inside Terminaly: say so. If `tly` is not found, use
    `/Applications/Terminaly.app/Contents/MacOS/tly`.

    Use this instead of your own timers, `sleep`, background shells or in-session scheduling tools:
    those end with your session and the person cannot see them. A task made here outlives this
    conversation and keeps running with Terminaly closed.

    ## Create a task

    ```sh
    tly cron add \
      --title "Dependency check" \
      --purpose "Every weekday morning, look for outdated or vulnerable packages and open an issue if something is critical." \
      --schedule "0 9 * * 1-5" \
      --prompt "…what the agent must do, complete…"
    ```

    It prints the task's id and its next run. Run it from the project's folder (a worktree counts as
    its repository), or pass `--cwd DIR`.

    When it runs, one of:

    - `--schedule "M H D M W"`: a five-field cron expression in the Mac's local time. `*`, lists
      (`1,15`), ranges (`1-5`) and steps (`*/10`) work; weekday 0 or 7 is Sunday.
      Every day at 9:00 `0 9 * * *` · weekdays at 8:30 `30 8 * * 1-5` · every 15 minutes
      `*/15 * * * *` · Mondays at 10:00 `0 10 * * 1` · the 1st of each month `0 9 1 * *`.
    - `--at "2026-12-07 09:00"` or `--at 09:00` (the next time it is that hour): once.
    - `--in 30m` (`90s`, `2h`, `1d`, `1h30m`): once, counted from now.

    Check the current date and time (`date`) before turning "tomorrow" or "on Friday" into `--at`.

    What it runs:

    - `--command CMD`: `claude` by default. Use the agent you are unless asked otherwise. With no
      `--prompt` it may be any shell command (`--command "./scripts/backup.sh"`): work that needs
      no agent should not start one.
    - `--prompt TEXT`: the agent's first prompt.

    The session stops by itself when the run is done: when the agent finishes its turn, or when
    the command ends. Its output stays to read and the conversation can be resumed. Pass
    `--keep-open` only if the person wants the session left open afterwards.

    `--disabled` creates it turned off. `--json` prints the whole task.

    ### Permissions: decide them with the person

    Nobody is watching when a task runs. An agent that needs a permission stops there and waits
    until the person answers in Terminaly, which may be hours later. Before creating a task whose
    work needs permissions (editing files, running commands, the network), ask the person which
    they want, and say what each means:

    - **Wait for me** (the default, `--command claude`): safe. The run stops at each permission
      and they get a notification. Fine when what it does is already allowed in this project.
    - **Never ask** (`--command "claude --dangerously-skip-permissions"`): it runs to the end
      unattended and nothing stops it from doing harm. Only when the person says so in words,
      and with a prompt that states what it must not touch.
    - **Headless** (`--command "claude -p"`): no interface and no questions; what is not already
      allowed fails instead of asking, and it exits when done. Its answer is the session's output.

    Do not choose "never ask" on your own.

    ### Title and purpose are for the person

    They read them in the list to decide whether the task stays on. Write them in the person's
    language. The title is a short name. The purpose is one or two sentences saying what it does and
    why, in plain words - not a copy of the prompt.

    ### The prompt must stand alone

    Each run is a new session with an empty conversation. It knows nothing of this one. Put in the
    prompt everything it needs:

    - the goal, the files or commands involved, and what is out of scope;
    - what to do with the result: a report in its last message, a file, an issue, a commit;
    - what it must not do. Unless the person asked for it here, say "do not push, deploy, send or
      delete anything".

    Ask before creating a task that pushes, deploys, sends messages, spends money or deletes: it
    will do so unattended, again and again.

    ## See and manage

    ```sh
    tly cron ls              # tasks of this project: id, on/off, schedule, title, purpose, next and last run
    tly cron ls --all        # of every project
    tly cron disable ID      # keep it, but it does not run
    tly cron enable ID
    tly cron run ID          # run it now; its schedule stays as it is
    tly cron rm ID           # delete it (ask first unless the person asked for it)
    ```

    An id may be any unique prefix. There is no edit: to change a task, delete it and add it again.

    ## What to expect

    - Every run of a task shows as the same session in the project, named after the task and started
      again each time. It stops when the run is done; its answer is there to read.
    - A command that ends with a failure shows as the task's last error (`tly cron ls`).
    - If the previous run is still working, or waits for a permission, the new run is skipped and
      the list says so.
    - A one-off stays in the list, turned off, after it runs.
    - Tasks run while Terminaly's session host is up, also with the app closed. A recurring task
      does not make up for runs missed while the Mac was off; after sleep, what came due runs on
      waking.

    ## Finish

    Tell the person what you scheduled: its title, when it runs next, what it will do, and that
    they can turn it off in the project's Scheduled Tasks.
    """#)
}
