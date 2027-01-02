// Help for the web page. The same file serves the Mac app's page and Terminaly Server: blocks marked
// `only: "mac"` or `only: "server"` show in one of them. Blocks: h (heading), p, ul, keys (two columns),
// code (with a copy button) and note; text takes **bold** and `code`. Keep both languages the same shape.
(() => {
  "use strict";

  const ui = {
    en: { title: "Help", search: "Search", none: "No results", close: "Close", copy: "Copy", copied: "Copied", topics: "Topics" },
    es: { title: "Ayuda", search: "Buscar", none: "Sin resultados", close: "Cerrar", copy: "Copiar", copied: "Copiado", topics: "Temas" },
  };

  const content = {
    en: [
      { id: "start", title: "Getting started", blocks: [
        { p: "This page shows the agent sessions that Terminaly runs: Claude Code, Codex, opencode or plain shells. Each one keeps running when you close the page; you come back and it is where you left it." },
        { only: "mac", p: "It is the same set of sessions as the Terminaly app on your Mac. What you do here shows there, and the other way round." },
        { only: "server", p: "The sessions run on the server, under the `tly` service. You manage everything from this page or with the `tly` command over SSH." },
        { h: "The list" },
        { ul: [
          "**Projects** are folders. Click a project's name to fold it. To reorder them, drag a name; on a touch screen, hold it first. The order is kept in this browser.",
          "**Search**: the magnifier in the header, or **⌘K** (**Ctrl+K** outside the terminal on other systems), finds a project or a session in any workspace as you type. A project comes with its sessions; arrows and Enter open one.",
          "**Sessions** sit under their project. Click one to open its terminal.",
          "**+** next to a project starts a new session there: pick the agent.",
        ] },
        { only: "server", ul: [
          "**+** in the header adds a project: a folder on the server, in the workspace shown here. The **…** of a project removes it (the folder is not touched).",
          "To make the list wider or narrower, drag the line between it and the terminal. Double-click the line to restore it.",
          "The button at the foot of the list folds it to the workspace icons; click one to open the list there.",
        ] },
        { only: "mac", ul: [
          "To make the list wider or narrower, drag the line between it and the terminal. Double-click the line to restore it.",
          "The button at the foot of the list folds it to the workspace icons; click one to open the list there.",
          "**+** in the header adds a project (a folder on the Mac, in the workspace shown here) or opens a terminal in your home folder, in no project: those are listed last, under **No project**, in every workspace. Renaming and removing projects is in the Mac app.",
        ] },
        { h: "Workspaces" },
        { p: "Groups of projects, each with its icon and color." },
        { only: "mac", p: "The same ones as in the Mac app, with their icons and colors: what you change here changes there." },
        { ul: [
          "The icons at the bottom of the list switch between them; the first one shows all, in sections that fold. A number on an icon is how many of its sessions need an answer.",
          "**+** next to the icons creates a workspace: name, color and icon.",
          "To move a project, drag its name onto an icon (on a touch screen, hold it first), or use its **…** menu. Its sessions keep running.",
        ] },
        { only: "server", p: "To rename a workspace, change its color or icon, or delete it, open it and use the **…** next to its name (or right-click its icon). Deleting it moves its projects to the one beside it." },
        { only: "mac", p: "Renaming, restyling and deleting a workspace is in the Mac app." },
        { h: "Several windows" },
        { p: "On a computer, the **Open** column on the right has every running session, from any workspace, always in the same order. Those on screen are highlighted." },
        { ul: [
          "Click one to bring it to the active window, the one with the colored border.",
          "The buttons at the top of the column show one, two or four windows. Click a window to make it the active one.",
          "Drag a session from the column onto a window to open it there. If it was already on screen, the two swap.",
          "The arrows button in a window's header enlarges it alone; press it again to bring the others back.",
          "The button at the foot of the column folds it to initials. Point at one to see its project, what it is doing, its branch and what it uses.",
        ] },
        { only: "mac", p: "A session has one size for every screen: in two or four windows it is narrower in the Mac app too, until you go back to it there." },
        { only: "mac", h: "Several machines" },
        { only: "mac", p: "With Terminaly on more than one Mac, one page can show them all, one at a time. Open the menu at the top left (**Terminaly**) and choose **Add machine…**:" },
        { only: "mac", ul: [
          "On the other Mac, turn on **Settings → Web** and, under **Other machines**, allow the address the dialog shows: the one of this page.",
          "Paste here its link (**Copy Link with Token**), or its address and token.",
          "Switch from the same menu. The machines and their tokens are kept in this browser, which must reach each one by itself (same network or VPN).",
        ] },
        { only: "mac", note: "The page comes from the machine you opened it on: if that one is off, it does not load. Install it on the home screen from the one that is always on." },
        { h: "What the colours mean" },
        { keys: [
          ["Blue", "Working. The line under the name says what it is doing: `Edit app.js`, `Bash: npm test`."],
          ["Green", "Ready: the turn is finished and it waits for you."],
          ["Amber", "Needs your answer: a permission or a question."],
          ["Violet", "Paused."],
          ["Grey", "Stopped. Start it again to keep working."],
        ] },
        { only: "server", note: "Colours and permissions need the agent's hooks: run `tly hooks install` once on the server. Without them a session only shows working while text comes out." },
        { only: "mac", note: "Colours and permissions need the agent's hooks: install them in the Mac app, **Settings → Agents**." },
      ] },

      { id: "sessions", title: "Working with sessions", blocks: [
        { h: "The terminal" },
        { p: "It is the agent's real terminal: type as you would on the machine. On a phone, the bar under it gives the keys the keyboard lacks: Esc, Tab, arrows, Ctrl‑C and Enter. **Paste** opens a box where you can paste or dictate text and send it to the terminal: a phone cannot paste into the terminal itself." },
        { p: "To keep it as an app on an iPhone or iPad: open this page in Safari, **Share → Add to Home Screen**. It opens full screen, without the browser bars, and asks for the access token once more the first time: a home screen app keeps its own data. Drag a finger over the terminal to scroll back." },
        { only: "mac", h: "Dictate" },
        { only: "mac", p: "The microphone button in the header records what you say and types it into the session as text. Read it and press Enter yourself. While it listens, choose who turns it into text: **OpenRouter** (needs your key; better with technical words) or **TinyASR** (on the Mac: free, no key, a 34 MB download the first time; Spanish, English, Italian and Portuguese). Key, model and language: **…** on a running session, **Voice Dictation…**. **Test Voice** there shows what was understood without typing anything." },
        { only: "mac", note: "Browsers only allow the microphone on HTTPS pages or on the same computer (`http://localhost:7878` on the Mac). On a phone over plain HTTP, use **Paste** and the microphone of the keyboard. With OpenRouter the audio goes to it and to the provider of the model; with TinyASR it does not leave the Mac." },
        { h: "Permissions" },
        { p: "When an agent asks for permission, a bar appears under the terminal with **Allow** and **Deny**. Allow accepts the option the agent has marked; Deny sends Esc. You can also answer in the terminal itself." },
        { h: "The session menu" },
        { p: "Right‑click a session, or use its **…** button." },
        { keys: [
          ["Pause · Continue", "Freeze its processes. Frees CPU, not memory."],
          ["Restart", "Stop it and start it again, resuming the conversation if there is one."],
          ["Stop", "End its process. The session stays in the list to resume later."],
          ["Resume · Start", "Start a stopped session. **Start Fresh** begins a new conversation."],
          ["MCP servers", "Claude sessions only. See its own topic."],
        ] },
        { only: "server", keys: [
          ["Clear Context", "Sends the agent's own command (`/clear` in Claude, `/new` in Codex and opencode)."],
          ["Show Changes…", "Files changed in its folder and, on a branch, the commits not yet merged."],
          ["Pin · Unpin", "Pinned sessions go first in their project."],
          ["Delete", "Forget a stopped session. Its conversation can no longer be resumed from here."],
        ] },
        { only: "mac", keys: [
          ["Delete", "Remove the session, here and in the Mac app. It asks first. A running one is stopped, and its workers go with it."],
        ] },
        { only: "mac", p: "Renaming, archiving, worktrees, Show Changes and sending to several sessions are in the Mac app." },
        { only: "server", h: "Send to several sessions" },
        { only: "server", p: "The arrow button in the header sends one prompt to several running sessions. Tick them, or name them in the text:" },
        { only: "server", code: "@api @web run the tests and tell me what fails" },
        { only: "server", p: "`@name` matches the start of a session's name or of one of its words. A session with a pending permission is skipped: the Enter would accept it." },
        { only: "server", h: "Agents in a sandbox" },
        { only: "server", p: "Where Docker Sandboxes (`sbx`) is installed, the **+** of a project also offers **Claude in a sandbox** and **Codex in a sandbox**: the agent runs in its own small virtual machine, without asking for permissions, and only sees the project folder." },
        { only: "server", ul: [
          "The session carries a **sandbox** label. Starting it again goes back into the same sandbox; it does not create another.",
          "**Sandboxes…** in the project's **…** menu lists the project's sandboxes, to open, stop or delete them.",
          "Deleting the session keeps the sandbox: open it again from that list.",
          "For the colours and permissions inside a sandbox, run `tly sandbox bridge install` once on the server (experimental). Sandboxes created afterwards report their status.",
        ] },
        { h: "Ideas" },
        { p: "A place to write down what you would like done in a project, and to hand it to an agent when you want." },
        { ul: [
          "**Ideas…** in the project's **…** menu opens them. A project with open ideas shows a **light bulb** with how many.",
          "Write the idea in a line or two and **Add Idea**. Its text can be edited later: it is saved when you leave the field.",
          "**Polish** has a model read the project and turn the idea into a brief: goal, scope, steps and how to check it. You can edit the brief. If the idea needs a decision of yours, the model asks instead: each question has its own field, and **Answer** sends them for the model to write the brief.",
          "**Go on from the idea**: the field under it takes what you say next. Before launching it goes to the model, which writes the brief again with that taken in (“smaller”, “leave the database alone”). After launching it goes to the idea's agent, which goes on with its conversation even if its session had stopped. What you said and what the agent reported stay under the idea.",
          "**Launch** starts an agent on the brief (or on the idea as written) in its own branch and worktree. It commits there, does not push or merge, and its session stops when the turn is done.",
          "The idea then says **In progress**, **Needs input** (a permission, or a question the agent asks at its terminal before it is up, like whether to trust the folder: answer it in the session) or **To review**, with the commits and files its branch holds. **Show Session** opens it.",
          "**Merge…** merges its branch into the one the project's folder is on and removes its worktree, its branch and its session. Nothing is pushed, and if it does not merge cleanly nothing changes; the agent's work must be committed and the project must have no uncommitted changes. **Discard…** deletes that work and keeps the idea. **Done** is for an idea settled some other way.",
        ] },
        { h: "Scheduled tasks" },
        { p: "Ask an agent to do something at a given time, or every so often (“every weekday at 9, summarise yesterday's commits”). It creates a scheduled task in the project with `tly cron add`, with a title and the reason for it." },
        { ul: [
          "A project with tasks shows a **clock** with how many are on. It opens the list; so does **Scheduled tasks…** in the project's **…** menu.",
          "Each task shows its purpose, when it runs and what it runs. The **checkbox** turns it on or off.",
          "**Run Now** runs it without waiting. **Show Session** opens its session: each run starts that same session again, with a clean conversation, and stops it when the agent finishes its turn or the command ends.",
          "A task may run any command, not only an agent: `--command \"./scripts/backup.sh\"` with no prompt. If it fails, the list says so.",
          "A run is skipped while the previous one is still working or waits for a permission. The list says so.",
          "Tasks run while the session host is up. Runs missed while the machine was off are not made up.",
        ] },
        { only: "mac", p: "For agents to know how, install the scheduling skill in Terminaly → Settings → Agents." },
        { only: "server", p: "For agents to know how, run `tly skill install` once on the server." },
        { h: "Sized for another screen" },
        { p: "A session has one size for every screen. If another device resized it, the terminal here scrolls and a bar offers **Fit Here**. Typing also claims the size back." },
      ] },

      { id: "cli", title: "The tly command", blocks: [
        { p: "`tly` is the command that runs the sessions. Use it from any terminal on the machine, from scripts, and so can an agent: it is how swarms work. Inside a session it is always on the `PATH`." },
        { only: "server", h: "Set up the server" },
        { only: "server", keys: [
          ["tly project add DIR", "Add a project (same as **+** here). `tly project ls` lists them."],
          ["tly preset add LABEL CMD", "Add an agent to the **+** menu of the projects."],
          ["tly hooks install", "Status, permissions and resume for Claude Code and Codex."],
          ["tly skill install", "The swarm skill."],
          ["tly notify set 'CMD'", "Run a command when a session needs input or finishes a turn."],
          ["tly web status", "The address and access token of this page."],
          ["tly web access", "Passkeys and signed-in browsers."],
        ] },
        { h: "See and start" },
        { keys: [
          ["tly ls", "List the sessions with their status."],
          ["tly new --cwd DIR --command claude", "Start a session. Prints its id."],
          ["  --title NAME", "The name shown in the list."],
          ["  --prompt TEXT", "First prompt for the agent."],
          ["  --worktree BRANCH", "Run it in a git worktree on that branch."],
        ] },
        { only: "server", keys: [
          ["tly ls --all", "Also the stopped ones."],
          ["tly start ID", "Start a stopped session, resuming its conversation. `--fresh` starts a new one."],
          ["tly new --sandbox --agent claude", "Run the agent in a Docker sandbox. `--name`, `--memory` and `--cpus` are optional."],
          ["tly sandbox ls", "The sandboxes of the projects. Also `tly sandbox stop NAME` and `rm NAME`."],
        ] },
        { h: "Scheduled tasks" },
        { keys: [
          ["tly cron add --title T --purpose P --schedule \"0 9 * * 1-5\" --prompt \"…\"", "A task in this folder's project. Instead of `--schedule`: `--at \"2026-12-07 09:00\"` or `--in 30m` for once. `--command` chooses the agent (claude) or any command; `--keep-open` leaves the session open afterwards."],
          ["tly cron ls", "The tasks of this project. `--all` for every project."],
          ["tly cron disable ID", "Also `enable`, `run` (now) and `rm`."],
        ] },
        { h: "Talk to a session" },
        { keys: [
          ["tly send ID text --enter", "Type text into it and press Enter."],
          ["tly ask ID text", "Send a prompt, wait for the turn and print the answer."],
          ["tly result ID", "The answer of its last finished turn."],
          ["tly wait ID…", "Wait until the sessions are ready or need an answer. `--any` returns with the first one."],
          ["tly logs ID --lines 80", "Its recent output."],
          ["tly attach ID", "Use it from this terminal. Detach with `Ctrl-\\`."],
        ] },
        { h: "Stop" },
        { keys: [
          ["tly pause ID · tly resume ID", "Freeze and continue."],
          ["tly kill ID", "End its process. `--tree` includes its workers."],
          ["tly rm ID", "End it and forget it."],
          ["tly shutdown", "Stop the service and every session."],
        ] },
        { p: "An id can be shortened to its first characters, as long as it is unique." },
        { h: "Example" },
        { p: "Start an agent with a task, wait for it and read what it answers:" },
        { code: "id=$(tly new --cwd ~/code/shop --command claude --title \"Tests\" \\\n  --prompt \"Run the test suite and list the failing tests.\")\ntly wait $id --timeout 600\ntly result $id" },
        { note: "`tly ask` ends with status 0 when the agent answered, 2 when it needs your answer (nothing is sent while a permission is pending) and 3 on timeout." },
      ] },

      { id: "swarm", title: "Swarm: agents that start agents", blocks: [
        { p: "A swarm is one agent, the lead, that splits a big task among several workers. Each worker is a normal session on its own branch and folder. The lead briefs them, waits, reads their reports, reviews the changes and merges them." },
        { h: "Set it up" },
        { only: "server", ul: [
          "`tly skill install` on the server. It teaches Claude Code how to do it.",
          "`tly hooks install`: the lead needs to know when a worker has finished.",
          "At most 6 workers per session run at once.",
        ] },
        { only: "mac", ul: [
          "In the Mac app: **Settings → Agents → Swarm → Install Skill**. It teaches Claude Code and opencode how to do it.",
          "Install the hooks for your agent on the same page: the lead needs to know when a worker has finished.",
          "**Workers per session** sets how many may run at once (6 by default).",
        ] },
        { h: "Ask for one" },
        { p: "In a Claude session inside a git project, just ask:" },
        { code: "Use a swarm: one worker adds the CSV export, another the PDF export,\nand a third writes the tests for both. Review and merge when they finish." },
        { p: "or call the skill directly:" },
        { code: "/terminaly-swarm migrate the three API clients to the new SDK, one worker each" },
        { h: "What you see" },
        { ul: [
          "Workers appear nested under the lead, which shows a summary of their statuses.",
          "A worker that needs a permission turns amber like any session: you answer it, not the lead.",
          "Stopping the lead stops its workers; starting it again resumes those with a saved conversation.",
        ] },
        { only: "server", ul: ["**Show Changes…** on a worker shows what it changed before it is merged."] },
        { h: "When it is worth it" },
        { p: "Only for parts that are independent: different files, nothing left to decide between them. Each worker is a whole agent and its work has to be reviewed. Two to four is the usual size. A small or tightly coupled task is faster done by one agent." },
        { h: "By hand" },
        { p: "The skill only uses `tly`. This is what the lead does, and you can do it yourself from a session:" },
        { code: "# 1. Start the workers, each on its branch, with a brief that stands alone\na=$(tly new --command claude --worktree swarm/csv --title \"CSV export\" \\\n  --prompt \"Add CSV export to reports/. Run npm test. Commit on this branch, do not push. End with a short report.\")\nb=$(tly new --command claude --worktree swarm/pdf --title \"PDF export\" \\\n  --prompt \"Add PDF export to reports/. Run npm test. Commit on this branch, do not push. End with a short report.\")\n\n# 2. Wait and read the reports\ntly wait $a $b --timeout 540\ntly result $a\ntly result $b\n\n# 3. Send one back if needed\ntly ask $a \"The date column is missing. Fix it and report.\"\n\n# 4. Review and merge, one branch at a time\ngit diff HEAD...swarm/csv\ngit merge swarm/csv\n\n# 5. Clean up\ntly rm $a" },
        { note: "Workers start from the last commit: they do not see changes you have not committed. A worker cannot start workers of its own." },
      ] },

      { id: "mcp", title: "MCP servers", blocks: [
        { p: "MCP servers give Claude Code extra tools: a browser, a design app, your task manager. Each one is a separate process in **every** session, often 100–300 MB. Ten sessions with five servers each is a lot of memory for tools most of them never use." },
        { h: "Switch them per project" },
        { ul: [
          "Open the **…** menu of a Claude session and choose **MCP servers**.",
          "Each server has a checkbox. It applies to that project (the whole repository, also its worktrees).",
          "It only affects new sessions: **Restart to apply** restarts this one, keeping its conversation.",
        ] },
        { p: "It is the same switch as `/mcp` inside Claude Code; Terminaly just puts it one click away." },
        { only: "mac", h: "Installed, but off until needed" },
        { only: "mac", p: "In the Mac app, **Settings → Agents → MCP servers** keeps a server installed and off by default: Terminaly switches it off the first time it starts a Claude session in each project. Switch it on here where you need it; your choice for that project is kept." },
        { h: "Where each server comes from" },
        { keys: [
          ["All projects", "Installed with `claude mcp add --scope user`."],
          ["This project", "Installed only for this project."],
          [".mcp.json", "Declared in the repository, shared with your team."],
          ["Plugin", "Comes with a Claude Code plugin."],
        ] },
        { note: "Connectors added on claude.ai are remote and do not appear here." },
      ] },

      { id: "trouble", title: "Memory and problems", blocks: [
        { h: "How much each session uses" },
        { p: "The foot of the list shows the total memory and CPU. Click it for the list by session, with buttons to pause or stop each one and **Pause idle sessions**." },
        { ul: [
          "**Pause** frees CPU, not memory.",
          "**Stop** frees memory. Resume the conversation later.",
          "Switching off MCP servers you do not use is what saves the most memory per session.",
        ] },
        { h: "The dot at the top of the list is not green" },
        { p: "The page has lost its connection and retries by itself. If it asks for the token again, it has changed." },
        { only: "server", p: "`tly web status` on the server shows the address and the token; `tly web token` makes a new one and `tly web password` sets a password of your own instead (12 characters or more), to keep in a password manager." },
        { only: "mac", p: "The address and the token are in the Mac app, **Settings → Web**. **Set Password…** there replaces the token with a password of your own (12 characters or more), to keep in a password manager." },
        { h: "An agent's status is wrong" },
        { only: "server", p: "Check the hooks with `tly hooks status`. Codex ignores new hooks until you approve them with `/hooks` inside Codex." },
        { only: "mac", p: "Check that its hooks are installed in the Mac app, **Settings → Agents**. Codex ignores new hooks until you approve them with `/hooks` inside Codex." },
        { only: "server", h: "Nothing responds, or after an update" },
        { only: "server", p: "Restart the session service: **Restart Session Service…** in the resources panel (the memory and CPU button below the list). It asks first, stops every session and resumes the agents that have a saved conversation; start the rest again here or with `tly start ID`. If the page itself does not respond, over SSH:" },
        { only: "server", code: "sudo systemctl restart tly" },
        { only: "mac", h: "Nothing responds, or after an update" },
        { only: "mac", p: "Restart the session service: **Restart Session Service…** in the resources panel (the memory and CPU button below the list), or in the Mac app, **Settings → General → Restart Session Host…**. It asks first, stops every session and resumes the agents that have a saved conversation. A service that is hung can only be replaced from the Mac app." },
        { h: "Ask for a passkey to sign in" },
        { only: "mac", p: "Open this page over HTTPS, at an address with a name, and choose **Passkeys…** in the menu of its title. From the first one on, signing in needs the password and Face ID, Touch ID or a security key, every 30 days in each browser, and addresses without a passkey stop working. In the Mac app, **Settings → Web** lists the passkeys and the signed-in browsers, signs any of them out and can allow one sign-in without passkey for a new device." },
        { only: "server", p: "Open this page over HTTPS, at an address with a name, and choose **Passkeys…** in the menu of its title. From the first one on, signing in needs the password and Face ID, Touch ID or a security key, every 30 days in each browser, and addresses without a passkey stop working. On the server, `tly web access` lists the passkeys and the signed-in browsers, `tly web revoke` removes one and `tly web allow-one` lets a new device in once without passkey." },
        { note: "This page is plain HTTP, without encryption: use it only on your own network or through a VPN. Never expose its port to the internet. Anyone with the token can use your sessions." },
      ] },
    ],

    es: [
      { id: "start", title: "Primeros pasos", blocks: [
        { p: "Esta página muestra las sesiones de agentes que ejecuta Terminaly: Claude Code, Codex, opencode o shells. Cada una sigue en marcha al cerrar la página; vuelves y está donde la dejaste." },
        { only: "mac", p: "Son las mismas sesiones que en la app Terminaly de tu Mac. Lo que haces aquí se ve allí, y al revés." },
        { only: "server", p: "Las sesiones corren en el servidor, bajo el servicio `tly`. Lo gestionas todo desde esta página o con el comando `tly` por SSH." },
        { h: "La lista" },
        { ul: [
          "Los **proyectos** son carpetas. Haz clic en el nombre de un proyecto para plegarlo. Para reordenarlos, arrastra un nombre; en una pantalla táctil, mantenlo pulsado antes. El orden se guarda en este navegador.",
          "**Buscar**: la lupa de la cabecera, o **⌘K** (**Ctrl+K** fuera del terminal en otros sistemas), encuentra un proyecto o una sesión de cualquier espacio mientras escribes. Un proyecto sale con sus sesiones; flechas y Enter abren una.",
          "Las **sesiones** van bajo su proyecto. Haz clic en una para abrir su terminal.",
          "El **+** junto a un proyecto arranca una sesión nueva ahí: elige el agente.",
        ] },
        { only: "server", ul: [
          "El **+** de la cabecera añade un proyecto: una carpeta del servidor, en el espacio que se ve aquí. El **…** de un proyecto lo quita (la carpeta no se toca).",
          "Para ensanchar o estrechar la lista, arrastra la línea que la separa del terminal. Doble clic en la línea la restaura.",
          "El botón del pie de la lista la pliega y deja los iconos de los espacios; haz clic en uno para abrir la lista ahí.",
        ] },
        { only: "mac", ul: [
          "Para ensanchar o estrechar la lista, arrastra la línea que la separa del terminal. Doble clic en la línea la restaura.",
          "El botón del pie de la lista la pliega y deja los iconos de los espacios; haz clic en uno para abrir la lista ahí.",
          "El **+** de la cabecera añade un proyecto (una carpeta del Mac, en el espacio que se ve aquí) o abre un terminal en tu carpeta de usuario, sin proyecto: esos salen al final, en **Sin proyecto**, en todos los espacios. Renombrar y quitar proyectos se hace en la app del Mac.",
        ] },
        { h: "Espacios de trabajo" },
        { p: "Grupos de proyectos, cada uno con su icono y su color." },
        { only: "mac", p: "Los mismos que en la app del Mac, con sus iconos y colores: lo que cambias aquí cambia allí." },
        { ul: [
          "Los iconos del pie de la lista cambian de espacio; el primero los enseña todos, en secciones que se pliegan. El número de un icono es cuántas de sus sesiones piden respuesta.",
          "El **+** junto a los iconos crea un espacio: nombre, color e icono.",
          "Para mover un proyecto, arrastra su nombre hasta un icono (en una pantalla táctil, mantenlo pulsado antes) o usa su menú **…**. Sus sesiones siguen en marcha.",
        ] },
        { only: "server", p: "Para renombrar un espacio, cambiar su color o su icono, o eliminarlo, ábrelo y usa el **…** junto a su nombre (o clic derecho en su icono). Al eliminarlo, sus proyectos pasan al espacio de al lado." },
        { only: "mac", p: "Renombrar, cambiar el aspecto y eliminar un espacio se hace en la app del Mac." },
        { h: "Varias ventanas" },
        { p: "En un ordenador, la columna **Abiertas** de la derecha tiene todas las sesiones en marcha, de cualquier espacio, siempre en el mismo orden. Las que están en pantalla salen resaltadas." },
        { ul: [
          "Haz clic en una para llevarla a la ventana activa, la del borde de color.",
          "Los botones de arriba de la columna enseñan una, dos o cuatro ventanas. Haz clic en una ventana para que sea la activa.",
          "Arrastra una sesión de la columna hasta una ventana para abrirla ahí. Si ya estaba en pantalla, las dos se cambian el sitio.",
          "El botón de las flechas de la cabecera de una ventana la amplía a ella sola; púlsalo otra vez para recuperar las demás.",
          "El botón del pie de la columna la pliega y deja las iniciales. Pon el ratón encima de una para ver su proyecto, lo que hace, su rama y lo que gasta.",
        ] },
        { only: "mac", p: "Una sesión tiene un solo tamaño para todas las pantallas: en dos o cuatro ventanas también se ve más estrecha en la app del Mac, hasta que vuelvas a ella allí." },
        { only: "mac", h: "Varias máquinas" },
        { only: "mac", p: "Con Terminaly en más de un Mac, una sola página puede enseñarlos todos, uno cada vez. Abre el menú de arriba a la izquierda (**Terminaly**) y elige **Añadir máquina…**:" },
        { only: "mac", ul: [
          "En el otro Mac, activa **Ajustes → Web** y, en **Otras máquinas**, permite la dirección que enseña el diálogo: la de esta página.",
          "Pega aquí su enlace (**Copiar enlace con token**), o su dirección y su token.",
          "Cambia de una a otra en el mismo menú. Las máquinas y sus tokens se guardan en este navegador, que tiene que llegar a cada una por sí mismo (misma red o VPN).",
        ] },
        { only: "mac", note: "La página viene de la máquina en la que la abriste: si está apagada, no carga. Instálala en la pantalla de inicio desde la que esté siempre encendida." },
        { h: "Qué significan los colores" },
        { keys: [
          ["Azul", "Trabajando. La línea bajo el nombre dice qué hace: `Edit app.js`, `Bash: npm test`."],
          ["Verde", "Lista: el turno ha acabado y te espera."],
          ["Ámbar", "Pide tu respuesta: un permiso o una pregunta."],
          ["Violeta", "En pausa."],
          ["Gris", "Detenida. Arráncala otra vez para seguir."],
        ] },
        { only: "server", note: "Los colores y los permisos necesitan los hooks del agente: ejecuta `tly hooks install` una vez en el servidor. Sin ellos, una sesión solo sale trabajando mientras escribe texto." },
        { only: "mac", note: "Los colores y los permisos necesitan los hooks del agente: instálalos en la app del Mac, **Ajustes → Agentes**." },
      ] },

      { id: "sessions", title: "Trabajar con sesiones", blocks: [
        { h: "El terminal" },
        { p: "Es el terminal real del agente: escribe como lo harías en la máquina. En el móvil, la barra de debajo da las teclas que le faltan al teclado: Esc, Tab, flechas, Ctrl‑C y Enter. **Pegar** abre un cuadro donde pegar o dictar texto y enviarlo al terminal: el móvil no puede pegar en el terminal directamente." },
        { p: "Para tenerla como app en un iPhone o iPad: abre esta página en Safari, **Compartir → Añadir a pantalla de inicio**. Se abre a pantalla completa, sin las barras del navegador, y la primera vez vuelve a pedir el token de acceso: una app de la pantalla de inicio guarda sus propios datos. Arrastra el dedo sobre el terminal para ver lo anterior." },
        { only: "mac", h: "Dictar" },
        { only: "mac", p: "El botón del micrófono de la cabecera graba lo que dices y lo escribe en la sesión como texto. Léelo y pulsa Enter tú. Mientras escucha, elige quién lo convierte en texto: **OpenRouter** (necesita tu clave; mejor con palabras técnicas) o **TinyASR** (en el Mac: gratis, sin clave, una descarga de 34 MB la primera vez; español, inglés, italiano y portugués). Clave, modelo e idioma: **…** en una sesión en marcha, **Dictado por voz…**. Ahí, **Probar voz** enseña lo que se ha entendido, sin escribir nada." },
        { only: "mac", note: "Los navegadores solo permiten el micrófono en páginas HTTPS o en el mismo ordenador (`http://localhost:7878` en el Mac). En un móvil por HTTP, usa **Pegar** y el micrófono del teclado. Con OpenRouter, el audio se envía a este y al proveedor del modelo; con TinyASR no sale del Mac." },
        { h: "Permisos" },
        { p: "Cuando un agente pide permiso, sale una barra bajo el terminal con **Permitir** y **Denegar**. Permitir acepta la opción que el agente tiene marcada; Denegar envía Esc. También puedes responder en el propio terminal." },
        { h: "El menú de la sesión" },
        { p: "Clic derecho en una sesión, o su botón **…**." },
        { keys: [
          ["Pausar · Continuar", "Congela sus procesos. Libera CPU, no memoria."],
          ["Reiniciar", "La detiene y la arranca otra vez, reanudando la conversación si la hay."],
          ["Detener", "Termina su proceso. La sesión sigue en la lista para reanudarla después."],
          ["Reanudar · Iniciar", "Arranca una sesión detenida. **Empezar de cero** abre una conversación nueva."],
          ["Servidores MCP", "Solo en sesiones de Claude. Tiene su propio tema."],
        ] },
        { only: "server", keys: [
          ["Limpiar contexto", "Envía el comando del propio agente (`/clear` en Claude, `/new` en Codex y opencode)."],
          ["Ver cambios…", "Archivos cambiados en su carpeta y, si tiene rama, los commits aún sin fusionar."],
          ["Fijar · Soltar", "Las sesiones fijadas van primero en su proyecto."],
          ["Eliminar", "Olvida una sesión detenida. Su conversación ya no se puede reanudar desde aquí."],
        ] },
        { only: "mac", keys: [
          ["Eliminar", "Quita la sesión, aquí y en la app del Mac. Pregunta antes. Si está en marcha se detiene, y sus workers se van con ella."],
        ] },
        { only: "mac", p: "Renombrar, archivar, worktrees, Ver cambios y enviar a varias sesiones están en la app del Mac." },
        { only: "server", h: "Enviar a varias sesiones" },
        { only: "server", p: "El botón de la flecha en la cabecera envía un prompt a varias sesiones en marcha. Márcalas, o nómbralas en el texto:" },
        { only: "server", code: "@api @web ejecutad los tests y decidme qué falla" },
        { only: "server", p: "`@nombre` casa con el principio del nombre de una sesión o de una de sus palabras. La que tiene un permiso pendiente se salta: el Enter lo aceptaría." },
        { only: "server", h: "Agentes en un sandbox" },
        { only: "server", p: "Donde está instalado Docker Sandboxes (`sbx`), el **+** de un proyecto ofrece también **Claude en un sandbox** y **Codex en un sandbox**: el agente corre en su propia máquina virtual pequeña, sin pedir permisos, y solo ve la carpeta del proyecto." },
        { only: "server", ul: [
          "La sesión lleva la etiqueta **sandbox**. Arrancarla otra vez vuelve a entrar en el mismo sandbox; no crea otro.",
          "**Sandboxes…** en el menú **…** del proyecto lista los sandboxes del proyecto, para abrirlos, detenerlos o eliminarlos.",
          "Eliminar la sesión conserva el sandbox: ábrelo otra vez desde esa lista.",
          "Para los colores y los permisos dentro de un sandbox, ejecuta `tly sandbox bridge install` una vez en el servidor (experimental). Los sandboxes creados después informan de su estado.",
        ] },
        { h: "Ideas" },
        { p: "Un sitio donde apuntar lo que te gustaría hacer en un proyecto, y dárselo a un agente cuando quieras." },
        { ul: [
          "**Ideas…** en el menú **…** del proyecto las abre. Un proyecto con ideas abiertas muestra una **bombilla** con cuántas.",
          "Escribe la idea en una línea o dos y **Añadir idea**. Su texto se puede editar después: se guarda al salir del campo.",
          "**Pulir** hace que un modelo lea el proyecto y convierta la idea en un encargo: objetivo, alcance, pasos y cómo comprobarlo. Puedes editar el encargo. Si la idea necesita una decisión tuya, el modelo pregunta: cada pregunta tiene su campo, y **Responder** las envía para que el modelo escriba el encargo.",
          "**Sigue desde la idea**: el campo de debajo recibe lo que digas después. Antes de lanzarla va al modelo, que vuelve a escribir el encargo teniéndolo en cuenta («más pequeño», «sin tocar la base de datos»). Después de lanzarla va al agente de la idea, que sigue con su conversación aunque su sesión se hubiera detenido. Lo que dijiste y lo que informó el agente quedan debajo de la idea.",
          "**Lanzar** arranca un agente con el encargo (o con la idea tal cual) en su propia rama y worktree. Hace commit ahí, no hace push ni merge, y su sesión se detiene al acabar el turno.",
          "La idea dice entonces **En marcha**, **Pide respuesta** (un permiso, o una pregunta que el agente hace en su terminal antes de arrancar, como si confías en la carpeta: respóndela en la sesión) o **Por revisar**, con los commits y archivos que tiene su rama. **Ver sesión** la abre.",
          "**Fusionar…** fusiona su rama en la que tiene la carpeta del proyecto y quita su worktree, su rama y su sesión. No se hace push, y si no se fusiona limpiamente no cambia nada; el trabajo del agente debe estar en un commit y el proyecto no debe tener cambios sin commit. **Descartar…** elimina ese trabajo y conserva la idea. **Hecha** es para una idea resuelta de otra forma.",
        ] },
        { h: "Tareas programadas" },
        { p: "Pide a un agente que haga algo a una hora concreta, o cada cierto tiempo («cada día laborable a las 9, resume los commits de ayer»). Él crea una tarea programada en el proyecto con `tly cron add`, con un título y el motivo." },
        { ul: [
          "Un proyecto con tareas muestra un **reloj** con las que están activas. Abre la lista; también **Tareas programadas…** en el menú **…** del proyecto.",
          "Cada tarea muestra su propósito, cuándo se ejecuta y qué ejecuta. La **casilla** la activa o la desactiva.",
          "**Ejecutar ahora** la ejecuta sin esperar. **Ver sesión** abre su sesión: cada ejecución arranca esa misma sesión otra vez, con la conversación limpia, y la detiene cuando el agente acaba su turno o el comando termina.",
          "Una tarea puede ejecutar cualquier comando, no solo un agente: `--command \"./scripts/backup.sh\"` sin prompt. Si falla, la lista lo dice.",
          "Una ejecución se salta mientras la anterior sigue trabajando o espera un permiso. La lista lo dice.",
          "Las tareas se ejecutan mientras el servicio de sesiones está en marcha. Lo que tocaba con la máquina apagada no se recupera.",
        ] },
        { only: "mac", p: "Para que los agentes sepan hacerlo, instala la skill de programación en Terminaly → Ajustes → Agentes." },
        { only: "server", p: "Para que los agentes sepan hacerlo, ejecuta `tly skill install` una vez en el servidor." },
        { h: "Ajustado a otra pantalla" },
        { p: "Una sesión tiene un solo tamaño para todas las pantallas. Si otro dispositivo la redimensionó, aquí el terminal hace scroll y una barra ofrece **Ajustar aquí**. Escribir también reclama el tamaño." },
      ] },

      { id: "cli", title: "El comando tly", blocks: [
        { p: "`tly` es el comando que ejecuta las sesiones. Úsalo desde cualquier terminal de la máquina y desde scripts, y un agente también: así funcionan los swarms. Dentro de una sesión está siempre en el `PATH`." },
        { only: "server", h: "Preparar el servidor" },
        { only: "server", keys: [
          ["tly project add DIR", "Añade un proyecto (igual que el **+** de aquí). `tly project ls` los lista."],
          ["tly preset add NOMBRE CMD", "Añade un agente al menú **+** de los proyectos."],
          ["tly hooks install", "Estado, permisos y reanudar para Claude Code y Codex."],
          ["tly skill install", "La skill de swarm."],
          ["tly notify set 'CMD'", "Ejecuta un comando cuando una sesión pide respuesta o acaba un turno."],
          ["tly web status", "La dirección y el token de acceso de esta página."],
          ["tly web access", "Passkeys y navegadores con la sesión abierta."],
        ] },
        { h: "Ver y arrancar" },
        { keys: [
          ["tly ls", "Lista las sesiones con su estado."],
          ["tly new --cwd DIR --command claude", "Arranca una sesión. Imprime su id."],
          ["  --title NOMBRE", "El nombre que sale en la lista."],
          ["  --prompt TEXTO", "Primer prompt para el agente."],
          ["  --worktree RAMA", "La ejecuta en un worktree de git en esa rama."],
        ] },
        { only: "server", keys: [
          ["tly ls --all", "También las detenidas."],
          ["tly start ID", "Arranca una sesión detenida, reanudando su conversación. `--fresh` empieza una nueva."],
          ["tly new --sandbox --agent claude", "Ejecuta el agente en un sandbox de Docker. `--name`, `--memory` y `--cpus` son opcionales."],
          ["tly sandbox ls", "Los sandboxes de los proyectos. También `tly sandbox stop NOMBRE` y `rm NOMBRE`."],
        ] },
        { h: "Tareas programadas" },
        { keys: [
          ["tly cron add --title T --purpose P --schedule \"0 9 * * 1-5\" --prompt \"…\"", "Una tarea en el proyecto de esta carpeta. En vez de `--schedule`: `--at \"2026-12-07 09:00\"` o `--in 30m` para una sola vez. `--command` elige el agente (claude) o cualquier comando; `--keep-open` deja la sesión abierta después."],
          ["tly cron ls", "Las tareas de este proyecto. `--all` para todos los proyectos."],
          ["tly cron disable ID", "También `enable`, `run` (ahora) y `rm`."],
        ] },
        { h: "Hablar con una sesión" },
        { keys: [
          ["tly send ID texto --enter", "Escribe el texto en ella y pulsa Enter."],
          ["tly ask ID texto", "Envía un prompt, espera el turno e imprime la respuesta."],
          ["tly result ID", "La respuesta de su último turno terminado."],
          ["tly wait ID…", "Espera a que las sesiones estén listas o pidan respuesta. `--any` vuelve con la primera."],
          ["tly logs ID --lines 80", "Su salida reciente."],
          ["tly attach ID", "La usa desde este terminal. Sal con `Ctrl-\\`."],
        ] },
        { h: "Parar" },
        { keys: [
          ["tly pause ID · tly resume ID", "Congelar y continuar."],
          ["tly kill ID", "Termina su proceso. `--tree` incluye a sus workers."],
          ["tly rm ID", "La termina y la olvida."],
          ["tly shutdown", "Para el servicio y todas las sesiones."],
        ] },
        { p: "Un id se puede acortar a sus primeros caracteres, mientras sea único." },
        { h: "Ejemplo" },
        { p: "Arrancar un agente con una tarea, esperarlo y leer lo que responde:" },
        { code: "id=$(tly new --cwd ~/code/tienda --command claude --title \"Tests\" \\\n  --prompt \"Ejecuta los tests y lista los que fallan.\")\ntly wait $id --timeout 600\ntly result $id" },
        { note: "`tly ask` acaba con estado 0 si el agente respondió, 2 si pide tu respuesta (no se envía nada mientras hay un permiso pendiente) y 3 si se agota el tiempo." },
      ] },

      { id: "swarm", title: "Swarm: agentes que lanzan agentes", blocks: [
        { p: "Un swarm es un agente, el jefe, que reparte una tarea grande entre varios workers. Cada worker es una sesión normal en su propia rama y carpeta. El jefe les da el encargo, espera, lee sus informes, revisa los cambios y los fusiona." },
        { h: "Prepararlo" },
        { only: "server", ul: [
          "`tly skill install` en el servidor. Enseña a Claude Code cómo hacerlo.",
          "`tly hooks install`: el jefe necesita saber cuándo ha terminado un worker.",
          "Como mucho 6 workers por sesión en marcha a la vez.",
        ] },
        { only: "mac", ul: [
          "En la app del Mac: **Ajustes → Agentes → Swarm → Instalar skill**. Enseña a Claude Code y a opencode cómo hacerlo.",
          "Instala en la misma página los hooks de tu agente: el jefe necesita saber cuándo ha terminado un worker.",
          "**Workers por sesión** fija cuántos pueden estar en marcha a la vez (6 por defecto).",
        ] },
        { h: "Pedir uno" },
        { p: "En una sesión de Claude dentro de un proyecto git, pídelo sin más:" },
        { code: "Usa un swarm: un worker añade la exportación a CSV, otro la de PDF\ny un tercero escribe los tests de las dos. Revisa y fusiona cuando acaben." },
        { p: "o llama a la skill directamente:" },
        { code: "/terminaly-swarm migra los tres clientes de la API al SDK nuevo, un worker cada uno" },
        { h: "Qué ves" },
        { ul: [
          "Los workers salen anidados bajo el jefe, que lleva un resumen de sus estados.",
          "Un worker que pide un permiso se pone en ámbar como cualquier sesión: respondes tú, no el jefe.",
          "Detener al jefe detiene a sus workers; arrancarlo otra vez reanuda los que tienen conversación guardada.",
        ] },
        { only: "server", ul: ["**Ver cambios…** en un worker enseña lo que ha cambiado antes de fusionarlo."] },
        { h: "Cuándo compensa" },
        { p: "Solo con partes independientes: archivos distintos y nada por decidir entre ellas. Cada worker es un agente entero y su trabajo hay que revisarlo. Lo normal son de dos a cuatro. Una tarea pequeña o muy trabada la hace antes un solo agente." },
        { h: "A mano" },
        { p: "La skill solo usa `tly`. Esto es lo que hace el jefe, y puedes hacerlo tú desde una sesión:" },
        { code: "# 1. Arranca los workers, cada uno en su rama, con un encargo que se entienda solo\na=$(tly new --command claude --worktree swarm/csv --title \"Exportar CSV\" \\\n  --prompt \"Añade la exportación a CSV en reports/. Ejecuta npm test. Haz commit en esta rama, sin push. Acaba con un informe corto.\")\nb=$(tly new --command claude --worktree swarm/pdf --title \"Exportar PDF\" \\\n  --prompt \"Añade la exportación a PDF en reports/. Ejecuta npm test. Haz commit en esta rama, sin push. Acaba con un informe corto.\")\n\n# 2. Espera y lee los informes\ntly wait $a $b --timeout 540\ntly result $a\ntly result $b\n\n# 3. Devuélvele el trabajo a uno si hace falta\ntly ask $a \"Falta la columna de fecha. Arréglalo e informa.\"\n\n# 4. Revisa y fusiona, una rama cada vez\ngit diff HEAD...swarm/csv\ngit merge swarm/csv\n\n# 5. Limpia\ntly rm $a" },
        { note: "Los workers parten del último commit: no ven los cambios que no hayas confirmado. Un worker no puede lanzar workers." },
      ] },

      { id: "mcp", title: "Servidores MCP", blocks: [
        { p: "Los servidores MCP dan a Claude Code herramientas extra: un navegador, una app de diseño, tu gestor de tareas. Cada uno es un proceso aparte en **cada** sesión, a menudo de 100 a 300 MB. Diez sesiones con cinco servidores cada una son mucha memoria para herramientas que casi ninguna usa." },
        { h: "Encenderlos y apagarlos por proyecto" },
        { ul: [
          "Abre el menú **…** de una sesión de Claude y elige **Servidores MCP**.",
          "Cada servidor tiene su casilla. Vale para ese proyecto (el repositorio entero, también sus worktrees).",
          "Solo afecta a sesiones nuevas: **Reiniciar para aplicar** reinicia esta, conservando su conversación.",
        ] },
        { p: "Es el mismo interruptor que `/mcp` dentro de Claude Code; Terminaly solo lo deja a un clic." },
        { only: "mac", h: "Instalado, pero apagado hasta que haga falta" },
        { only: "mac", p: "En la app del Mac, **Ajustes → Agentes → Servidores MCP** deja un servidor instalado y apagado por defecto: Terminaly lo apaga la primera vez que arranca una sesión de Claude en cada proyecto. Enciéndelo aquí donde lo necesites; lo que elijas para ese proyecto se conserva." },
        { h: "De dónde sale cada servidor" },
        { keys: [
          ["Todos los proyectos", "Instalado con `claude mcp add --scope user`."],
          ["Este proyecto", "Instalado solo para este proyecto."],
          [".mcp.json", "Declarado en el repositorio, compartido con tu equipo."],
          ["Plugin", "Viene con un plugin de Claude Code."],
        ] },
        { note: "Los conectores añadidos en claude.ai son remotos y no salen aquí." },
      ] },

      { id: "trouble", title: "Memoria y problemas", blocks: [
        { h: "Cuánto usa cada sesión" },
        { p: "El pie de la lista muestra la memoria y la CPU totales. Haz clic para ver la lista por sesión, con botones para pausar o detener cada una y **Pausar sesiones inactivas**." },
        { ul: [
          "**Pausar** libera CPU, no memoria.",
          "**Detener** libera memoria. Reanuda la conversación después.",
          "Apagar los servidores MCP que no usas es lo que más memoria ahorra por sesión.",
        ] },
        { h: "El punto de encima de la lista no está verde" },
        { p: "La página ha perdido la conexión y reintenta sola. Si vuelve a pedir el token, es que ha cambiado." },
        { only: "server", p: "`tly web status` en el servidor muestra la dirección y el token; `tly web token` genera uno nuevo y `tly web password` pone en su lugar una contraseña tuya (12 caracteres o más), para guardarla en un gestor de contraseñas." },
        { only: "mac", p: "La dirección y el token están en la app del Mac, **Ajustes → Web**. **Establecer contraseña…** cambia el token por una contraseña tuya (12 caracteres o más), para guardarla en un gestor de contraseñas." },
        { h: "El estado de un agente no es correcto" },
        { only: "server", p: "Comprueba los hooks con `tly hooks status`. Codex ignora los hooks nuevos hasta que los apruebas con `/hooks` dentro de Codex." },
        { only: "mac", p: "Comprueba que sus hooks están instalados en la app del Mac, **Ajustes → Agentes**. Codex ignora los hooks nuevos hasta que los apruebas con `/hooks` dentro de Codex." },
        { only: "server", h: "Nada responde, o tras una actualización" },
        { only: "server", p: "Reinicia el servicio de sesiones: **Reiniciar el servicio de sesiones…** en el panel de recursos (el botón de memoria y CPU bajo la lista). Pregunta antes, detiene todas las sesiones y reanuda los agentes que tienen conversación guardada; el resto arráncalo otra vez aquí o con `tly start ID`. Si la página misma no responde, por SSH:" },
        { only: "server", code: "sudo systemctl restart tly" },
        { only: "mac", h: "Nada responde, o tras una actualización" },
        { only: "mac", p: "Reinicia el servicio de sesiones: **Reiniciar el servicio de sesiones…** en el panel de recursos (el botón de memoria y CPU bajo la lista), o en la app del Mac, **Ajustes → General → Reiniciar el servicio de sesiones…**. Pregunta antes, detiene todas las sesiones y reanuda los agentes que tienen conversación guardada. Un servicio colgado solo se puede sustituir desde la app del Mac." },
        { h: "Pedir una passkey para entrar" },
        { only: "mac", p: "Abre esta página por HTTPS, en una dirección con nombre, y elige **Passkeys…** en el menú de su título. Desde la primera, para entrar hacen falta la contraseña y Face ID, Touch ID o una llave de seguridad, cada 30 días en cada navegador, y las direcciones sin passkey dejan de funcionar. En la app del Mac, **Ajustes → Web** enseña las passkeys y los navegadores con la sesión abierta, cierra la de cualquiera y puede permitir una entrada sin passkey para un dispositivo nuevo." },
        { only: "server", p: "Abre esta página por HTTPS, en una dirección con nombre, y elige **Passkeys…** en el menú de su título. Desde la primera, para entrar hacen falta la contraseña y Face ID, Touch ID o una llave de seguridad, cada 30 días en cada navegador, y las direcciones sin passkey dejan de funcionar. En el servidor, `tly web access` lista las passkeys y los navegadores con la sesión abierta, `tly web revoke` quita una y `tly web allow-one` deja entrar una vez sin passkey a un dispositivo nuevo." },
        { note: "Esta página es HTTP sin cifrar: úsala solo en tu propia red o por VPN. Nunca expongas su puerto a internet. Cualquiera con el token puede usar tus sesiones." },
      ] },
    ],
  };

  const lang = (navigator.languages || [navigator.language]).some((l) => /^(es|ca|gl|eu)\b/i.test(l)) ? "es" : "en";
  const T = ui[lang];
  const fold = (s) => s.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();

  function el(tag, cls, text) {
    const e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text != null) e.textContent = text;
    return e;
  }

  // **bold** and `code` only, built as nodes: no HTML is ever parsed.
  function inline(parent, text) {
    for (const part of text.split(/(\*\*[^*]+\*\*|`[^`]+`)/)) {
      if (part.startsWith("**") && part.length > 4) parent.append(el("strong", null, part.slice(2, -2)));
      else if (part.startsWith("`") && part.length > 2) parent.append(el("code", null, part.slice(1, -1)));
      else if (part) parent.append(part);
    }
    return parent;
  }

  function blockText(b) {
    return [b.h, b.p, b.note, b.code, ...(b.ul || []), ...(b.keys || []).flat()].filter(Boolean).join(" ");
  }

  // The page is plain HTTP on the local network, where navigator.clipboard does not exist.
  function copy(text) {
    if (navigator.clipboard && window.isSecureContext) return navigator.clipboard.writeText(text).then(() => true, () => legacyCopy(text));
    return Promise.resolve(legacyCopy(text));
  }

  function legacyCopy(text) {
    const area = el("textarea");
    area.value = text;
    area.style.cssText = "position:fixed;opacity:0";
    dialog.append(area); // inside the modal, or it cannot take the focus
    area.select();
    let done = false;
    try { done = document.execCommand("copy"); } catch (_) { /* not supported */ }
    area.remove();
    return done;
  }

  function renderBlock(b) {
    if (b.h) return el("h3", null, b.h);
    if (b.p) return inline(el("p"), b.p);
    if (b.ul) {
      const ul = el("ul");
      for (const item of b.ul) ul.append(inline(el("li"), item));
      return ul;
    }
    if (b.keys) {
      const dl = el("dl", "help-keys");
      for (const [key, what] of b.keys) dl.append(el("dt", null, key), inline(el("dd"), what));
      return dl;
    }
    if (b.code) {
      const box = el("div", "help-code");
      const btn = el("button", "secondary compact", T.copy);
      btn.type = "button";
      btn.onclick = async () => {
        if (!(await copy(b.code))) return;
        btn.textContent = T.copied;
        setTimeout(() => { btn.textContent = T.copy; }, 1500);
      };
      box.append(el("pre", null, b.code), btn);
      return box;
    }
    return inline(el("p", "help-note"), b.note);
  }

  let dialog = null, nav = null, page = null, search = null;
  let topics = [], selected = "start";

  function build() {
    dialog = el("dialog", "help-dialog");
    dialog.setAttribute("aria-label", T.title);
    const card = el("div", "help-card");
    const side = el("div", "help-side");
    search = el("input");
    search.type = "search";
    search.placeholder = T.search;
    search.setAttribute("aria-label", T.search);
    search.oninput = render;
    nav = el("nav", "help-nav");
    nav.setAttribute("aria-label", T.topics);
    side.append(search, nav);
    const main = el("div", "help-main");
    page = el("div", "help-page");
    page.tabIndex = 0;
    const close = el("button", "icon-btn help-close", "×");
    close.type = "button";
    close.title = T.close;
    close.setAttribute("aria-label", T.close);
    close.onclick = () => dialog.close();
    main.append(close, page);
    card.append(side, main);
    dialog.append(card);
    // A click on the backdrop lands on the dialog itself.
    dialog.addEventListener("click", (ev) => { if (ev.target === dialog) dialog.close(); });
    document.body.append(dialog);
  }

  function render() {
    const words = fold(search.value).split(/\s+/).filter(Boolean);
    const shown = topics.filter((tp) => {
      const hay = fold(tp.title + " " + tp.blocks.map(blockText).join(" "));
      return words.every((w) => hay.includes(w));
    });
    const topic = shown.find((tp) => tp.id === selected) || shown[0];
    nav.replaceChildren();
    for (const tp of shown) {
      const b = el("button", null, tp.title);
      b.type = "button";
      if (tp === topic) b.setAttribute("aria-current", "true");
      b.onclick = () => { selected = tp.id; render(); };
      nav.append(b);
    }
    if (!shown.length) nav.append(el("p", "none", T.none));
    // On phones the topics are one scrolling row.
    nav.querySelector('[aria-current="true"]')?.scrollIntoView({ block: "nearest", inline: "nearest" });
    page.replaceChildren();
    if (topic) {
      page.append(el("h2", null, topic.title), ...topic.blocks.map(renderBlock));
      page.scrollTop = 0;
    }
  }

  /// `server`: the page is served by Terminaly Server, not by the Mac app.
  function open(server) {
    if (!dialog) build();
    const mode = server ? "server" : "mac";
    topics = content[lang].map((tp) => ({ ...tp, blocks: tp.blocks.filter((b) => !b.only || b.only === mode) }));
    search.value = "";
    render();
    if (!dialog.open) dialog.showModal();
  }

  window.TerminalyHelp = { open, content };
})();
