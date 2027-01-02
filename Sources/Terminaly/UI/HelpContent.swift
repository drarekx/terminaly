import Foundation

/// One page of the in-app help.
struct HelpTopic: Identifiable, Equatable {
    var id: String
    var title: String
    var icon: String
    var blocks: [HelpBlock]

    /// Everything a search looks at.
    var searchText: String {
        ([title] + blocks.map(\.plainText)).joined(separator: "\n")
    }
}

/// `text`, `bullets` and `note` take inline Markdown (`**bold**`, `` `code` ``).
enum HelpBlock: Equatable {
    case heading(String)
    case text(String)
    case bullets([String])
    /// Shortcut or command on the left, what it does on the right.
    case keys([[String]])
    /// Something to type or paste, with a copy button.
    case code(String)
    case note(String)

    var plainText: String {
        switch self {
        case .heading(let s), .text(let s), .code(let s), .note(let s): s
        case .bullets(let items): items.joined(separator: "\n")
        case .keys(let rows): rows.map { $0.joined(separator: " ") }.joined(separator: "\n")
        }
    }
}

/// The help text, in the two languages of the app. It lives here and not in `Localizable.strings`:
/// these are pages of prose, and a paragraph is a poor key for its own translation.
enum HelpContent {
    static var topics: [HelpTopic] {
        topics(spanish: Bundle.main.preferredLocalizations.first?.hasPrefix("es") == true)
    }

    static func topics(spanish: Bool) -> [HelpTopic] { spanish ? es : en }

    /// Topics whose title or text has every word of the query, ignoring case and accents.
    static func search(_ query: String, in topics: [HelpTopic]) -> [HelpTopic] {
        func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let words = fold(query).split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return topics }
        return topics.filter { topic in
            let text = fold(topic.searchText)
            return words.allSatisfy { text.contains($0) }
        }
    }

    // MARK: English

    private static let en: [HelpTopic] = [
        HelpTopic(id: "start", title: "Getting started", icon: "sparkles", blocks: [
            .text("Terminaly runs command-line agents (Claude Code, Codex, opencode) and plain shells side by side, and tells you which one is working, which one is done and which one is waiting for you."),
            .heading("Three levels"),
            .bullets([
                "**Workspace**: a set of projects with its own color and pane layout. Switch between them with the dots at the bottom of the sidebar.",
                "**Project**: a folder on your Mac. Add one with **⌘O**.",
                "**Session**: one agent or shell running in a project's folder. Start one with **⌘T** or the **+** next to the project.",
                "**No project**: **⇧⌘T** opens a terminal in your home folder that belongs to no project. Those are listed last, in every workspace.",
            ]),
            .heading("First steps"),
            .bullets([
                "Add a project (**⌘O**) and pick its folder.",
                "Press the **+** on the project and choose a preset: Shell, Claude or Codex. Add your own in **Settings → Presets**.",
                "Open **Settings → Agents** and install the hooks for the agents you use. With hooks, Terminaly knows exactly when an agent finishes a turn or asks for permission. Without them it guesses from the output.",
            ]),
            .heading("What the colors mean"),
            .keys([
                ["Blue", "Working. The line under the name says what it is doing: “Edit AppStore.swift”, “Bash: npm test”."],
                ["Green", "Ready: the turn is finished."],
                ["Amber", "Needs your answer: a permission or a question."],
                ["Violet", "Paused."],
                ["Grey", "Stopped or starting."],
            ]),
            .note("Sessions do not live in the app but in a small background service (`tly`). You can quit Terminaly and your agents keep working. Open it again and they are all there."),
        ]),

        HelpTopic(id: "sessions", title: "Sessions", icon: "terminal", blocks: [
            .text("Everything you can do with a session is in its **…** menu (or right-click on it) in the sidebar."),
            .heading("Running and stopping"),
            .keys([
                ["Pause / Continue", "Freezes the processes. Frees CPU, not memory."],
                ["Stop", "Ends the process and keeps the session. Frees its memory."],
                ["Resume Conversation", "Starts a stopped agent again in the same conversation."],
                ["Restart", "Stops and starts again with a fresh conversation."],
                ["Clear Context", "Sends the agent its own command for a new conversation (`/clear` or `/new`)."],
            ]),
            .heading("Keeping order"),
            .keys([
                ["Rename…", "The name shown in the sidebar."],
                ["Pin to Top", "Keeps it first in its project."],
                ["Archive", "Hides it without deleting it."],
                ["Delete", "Removes it. Its conversation can no longer be resumed from Terminaly."],
                ["Open in Split", "Shows it in a new pane next to the current one."],
            ]),
            .heading("When an agent asks for permission"),
            .text("The session turns amber and a bar appears under its terminal with **Allow** and **Deny**. You also get a notification, and the menu bar icon shows how many sessions are waiting, with the same two buttons."),
            .bullets([
                "**⌘J** jumps to the next session that needs an answer, in any workspace.",
                "**⇧⌘F** filters the sidebar by name, project, branch or status.",
            ]),
            .heading("One prompt to several sessions"),
            .text("**⇧⌘B** opens **Send to Sessions…**. Write the prompt and check the sessions, or name them in the text with `@name`:"),
            .code("@api @web run the tests and tell me what fails"),
            .text("A session showing a permission dialog is skipped, and you are told which."),
            .heading("Worktrees and changes"),
            .bullets([
                "**New Session in Worktree…** (the **+** of a git project) starts the agent on its own branch, in a folder next to the repository. Several agents can then work on the same project without stepping on each other.",
                "**Show Changes…** lists the files the agent changed and has not committed, and the commits of its branch.",
                "**Remove Worktree…** deletes the folder and keeps the branch. It refuses if there are uncommitted changes.",
            ]),
            .heading("Agents in a sandbox"),
            .text("Where Docker Sandboxes (`sbx`) is installed, the **+** of a project also offers **Claude in a Sandbox** and **Codex in a Sandbox**: the agent runs in its own small virtual machine and only sees the session's folder (its worktree, in a worktree session)."),
            .bullets([
                "The session carries a **sandbox** label. Starting it again goes back into the same sandbox; it does not create another.",
                "**Sandboxes…** in the project's **…** menu lists the project's sandboxes, to open, stop or delete them.",
                "Deleting the session keeps the sandbox: open it again from that list.",
                "For the status colours and notifications, install the status bridge once in **Settings → Agents → Sandboxes**. Sandbox sessions started afterwards report their status.",
            ]),
            .heading("Scheduled tasks"),
            .text("A project can have tasks that run on their own: at a given time, or every day, week or few minutes. You do not write them: ask an agent in the project (“every weekday at 9 check the dependencies”, “deploy this tomorrow at 8”) and it creates the task. Install the scheduling skill once in **Settings → Agents → Scheduled tasks** so the agent knows how."),
            .bullets([
                "A project with tasks shows a **clock** next to its name, with how many are on. Click it, or choose **Scheduled Tasks…** in the project's **…** menu.",
                "Each task shows its **purpose**, when it runs, what it runs and its last run. The **switch** turns it on or off; **Run Now** starts it at once; **Delete…** removes it.",
                "Each run starts the task's own session in the project, with a clean conversation, and stops it when the agent finishes its turn or the command ends. It is always the same session: its last answer is there to read, and **Resume** continues the conversation. A run that waits for a permission stays open until you answer.",
                "A run is skipped while the previous one is still working or waits for a permission. If the agent needs a permission, you get the usual notification.",
                "A task that runs once stays in the list, turned off, after it has run.",
                "Tasks run with Terminaly closed too, while the Mac is on. After sleep, what came due runs on waking; what a repeating task missed with the Mac off is not made up for.",
            ]),
            .heading("Ideas"),
            .text("A place to write down what you would like done in a project, and to hand it to an agent when you want. Open it with **Ideas…** in the project's **…** menu; a project with open ideas shows a **light bulb** next to its name, with how many."),
            .bullets([
                "Write the idea in a line or two and **Add Idea** (⌘↩). Its text can be edited later: it is saved when you leave the field. The same list is in the web page, so an idea can be written from the phone.",
                "**Polish** has a model read the project and turn the idea into a brief: goal, scope, steps and how to check it. You can edit the brief. If the idea needs a decision of yours, the model asks instead: each question has its own field, and **Answer** sends them for the model to write the brief.",
                "**Go on from the idea**: the field under it takes what you say next. Before launching it goes to the model, which writes the brief again with that taken in (“smaller”, “leave the database alone”). After launching it goes to the idea's agent, which goes on with its conversation even if its session had stopped. What you said and what the agent reported stay under the idea.",
                "**Launch** starts an agent on the brief (or on the idea as written) in its own branch and worktree. It commits there, does not push or merge, and its session stops when the turn is done.",
                "The idea then says **In progress**, **Needs input** (a permission, or a question the agent asks at its terminal before it is up, like whether to trust the folder: answer it in the session) or **To review**, with the commits and files its branch holds. **Show Session** opens it. **Show Changes…** shows what it did.",
                "**Merge…** merges its branch into the one the project's folder is on and removes its worktree, its branch and its session. Nothing is pushed, and if it does not merge cleanly nothing changes; the agent's work must be committed and the project must have no uncommitted changes. **Discard…** deletes that work and keeps the idea. **Done** is for an idea settled some other way. Deleting an idea keeps its session and its branch.",
            ]),
        ]),

        HelpTopic(id: "panes", title: "Panes and workspaces", icon: "rectangle.split.2x1", blocks: [
            .text("The window can show several sessions at once. Each workspace remembers its own layout."),
            .heading("Panes"),
            .keys([
                ["⌘D", "Split right."],
                ["⇧⌘D", "Split down."],
                ["⌘↩", "Zoom the pane to fill the window, and back."],
                ["⌘W", "Close the pane. The session keeps running."],
            ]),
            .text("Click a session in the sidebar to show it in the focused pane."),
            .heading("Workspaces"),
            .keys([
                ["⇧⌘N", "New workspace."],
                ["⌥⌘→  ⌥⌘←", "Next and previous workspace."],
                ["⌥⌘1 … ⌥⌘9", "Go to a workspace by its position."],
            ]),
            .text("Click the workspace name at the top of the sidebar to rename it or change its icon and color. To move a project to another workspace, use the project's **…** menu."),
        ]),

        HelpTopic(id: "shortcuts", title: "Keyboard shortcuts", icon: "keyboard", blocks: [
            .heading("Sessions"),
            .keys([
                ["⌘T", "New session with the first preset."],
                ["⇧⌘T", "Terminal in your home folder, in no project."],
                ["⌘K", "Command palette: every action, by name."],
                ["⌘]  ⌘[", "Next and previous session."],
                ["⌘J", "Next session that needs an answer."],
                ["⇧⌘F", "Filter the sidebar."],
                ["⇧⌘B", "Send a prompt to several sessions."],
                ["⇧⌘⌫", "Archive the session."],
                ["⌘F", "Search in the terminal."],
            ]),
            .heading("Projects and workspaces"),
            .keys([
                ["⌘O", "Add a project."],
                ["⇧⌘O", "Create a new project folder."],
                ["⇧⌘N", "New workspace."],
                ["⌥⌘→  ⌥⌘←", "Next and previous workspace."],
                ["⌥⌘1 … ⌥⌘9", "Workspace by position."],
            ]),
            .heading("Panes"),
            .keys([
                ["⌘D", "Split right."],
                ["⇧⌘D", "Split down."],
                ["⌘↩", "Zoom the pane."],
                ["⌘W", "Close the pane."],
            ]),
            .heading("App"),
            .keys([
                ["⌘,", "Settings."],
                ["⌘?", "This help."],
            ]),
        ]),

        HelpTopic(id: "cli", title: "The tly command", icon: "chevron.left.forwardslash.chevron.right", blocks: [
            .text("`tly` is the command that runs the sessions. You can use it from any terminal, from scripts, and so can an agent: it is how swarms work. Inside a Terminaly session it is always on the `PATH`."),
            .heading("See and start"),
            .keys([
                ["tly ls", "List the sessions with their status."],
                ["tly new --cwd DIR --command claude", "Start a session. Prints its id."],
                ["  --title NAME", "The name shown in Terminaly."],
                ["  --prompt TEXT", "First prompt for the agent."],
                ["  --worktree BRANCH", "Run it in a git worktree on that branch."],
                ["tly new --sandbox --agent claude", "Run the agent in a Docker sandbox. `--name`, `--memory` and `--cpus` are optional."],
                ["tly sandbox ls", "The sandboxes of the projects. Also `tly sandbox stop NAME` and `rm NAME`."],
                ["tly cron add --title T --purpose WHY --schedule \"0 9 * * 1-5\" --prompt TEXT", "Schedule a task in the project: an agent (`--command`, `claude` by default) with that prompt. `--at \"2026-12-07 09:00\"` or `--in 30m` run it once."],
                ["tly cron ls", "The project's scheduled tasks (`--all`: every project). Also `tly cron enable ID`, `disable`, `run` and `rm`."],
                ["tly idea add TEXT", "Write an idea down in this folder's project. `tly idea ls` lists them; `tly idea polish ID`, `launch`, `say ID TEXT`, `merge`, `discard`, `done` and `rm` do what the buttons do, and `show ID` prints its brief and what was said."],
            ]),
            .heading("Talk to a session"),
            .keys([
                ["tly send ID text --enter", "Type text into it and press Enter."],
                ["tly ask ID text", "Send a prompt, wait for the turn and print the answer."],
                ["tly result ID", "The answer of its last finished turn."],
                ["tly wait ID…", "Wait until the sessions are ready or need an answer. `--any` returns with the first one."],
                ["tly logs ID --lines 80", "Its recent output."],
                ["tly attach ID", "Use it from this terminal. Detach with `Ctrl-\\`."],
            ]),
            .heading("Stop"),
            .keys([
                ["tly pause ID · tly resume ID", "Freeze and continue."],
                ["tly kill ID", "End its process. `--tree` includes its workers."],
                ["tly rm ID", "End it and forget it."],
                ["tly shutdown", "Stop the service and every session."],
            ]),
            .text("An id can be shortened to its first characters, as long as it is unique."),
            .heading("Example"),
            .text("Start an agent with a task, wait for it and read what it answers:"),
            .code("id=$(tly new --cwd ~/code/shop --command claude --title \"Tests\" \\\n  --prompt \"Run the test suite and list the failing tests.\")\ntly wait $id --timeout 600\ntly result $id"),
            .note("`tly ask` ends with status 0 when the agent answered, 2 when it needs your answer (nothing is sent while a permission is pending) and 3 on timeout."),
        ]),

        HelpTopic(id: "swarm", title: "Swarm: agents that start agents", icon: "square.grid.2x2", blocks: [
            .text("A swarm is one agent, the lead, that splits a big task among several workers. Each worker is a normal session on its own branch and folder. The lead briefs them, waits, reads their reports, reviews the changes and merges them."),
            .heading("Set it up"),
            .bullets([
                "**Settings → Agents → Swarm → Install Skill**. It teaches Claude Code and opencode how to do it.",
                "Install the hooks for your agent on the same page: the lead needs to know when a worker has finished.",
                "**Workers per session** sets how many may run at once (6 by default).",
            ]),
            .heading("Ask for one"),
            .text("In a Claude session inside a git project, just ask:"),
            .code("Use a swarm: one worker adds the CSV export, another the PDF export,\nand a third writes the tests for both. Review and merge when they finish."),
            .text("or call the skill directly:"),
            .code("/terminaly-swarm migrate the three API clients to the new SDK, one worker each"),
            .heading("What you see"),
            .bullets([
                "Workers appear nested under the lead, with a summary of their statuses. Click the summary to fold them.",
                "**Show Swarm** (the lead's menu) lays out the lead and its workers in a grid. **Back to Layout** in the toolbar returns to what you had.",
                "**Show Changes…** on a worker shows what it changed before it is merged.",
                "A worker that needs a permission turns amber like any session: you answer it, not the lead.",
                "**Remove Finished Workers…** clears those that are done, with their worktrees.",
            ]),
            .heading("When it is worth it"),
            .text("Only for parts that are independent: different files, nothing left to decide between them. Each worker is a whole agent and its work has to be reviewed. Two to four is the usual size. A small or tightly coupled task is faster done by one agent."),
            .heading("By hand"),
            .text("The skill only uses `tly`. This is what the lead does, and you can do it yourself:"),
            .code("# 1. Start the workers, each on its branch, with a brief that stands alone\na=$(tly new --command claude --worktree swarm/csv --title \"CSV export\" \\\n  --prompt \"Add CSV export to reports/. Run npm test. Commit on this branch, do not push. End with a short report.\")\nb=$(tly new --command claude --worktree swarm/pdf --title \"PDF export\" \\\n  --prompt \"Add PDF export to reports/. Run npm test. Commit on this branch, do not push. End with a short report.\")\n\n# 2. Wait and read the reports\ntly wait $a $b --timeout 540\ntly result $a\ntly result $b\n\n# 3. Send one back if needed\ntly ask $a \"The date column is missing. Fix it and report.\"\n\n# 4. Review and merge, one branch at a time\ngit diff HEAD...swarm/csv\ngit merge swarm/csv\n\n# 5. Clean up\ntly rm $a"),
            .note("Workers start from the last commit: they do not see changes you have not committed. A worker cannot start workers of its own. Stopping, archiving or deleting the lead does the same to its workers."),
        ]),

        HelpTopic(id: "mcp", title: "MCP servers", icon: "puzzlepiece.extension", blocks: [
            .text("MCP servers give Claude Code extra tools: a browser, a design app, your task manager. Each one is a separate process in **every** session, often 100–300 MB. Ten sessions with five servers each is a lot of memory for tools most of them never use."),
            .heading("Switch them per project"),
            .bullets([
                "Open the **…** menu of a Claude session and unfold **MCP Servers**.",
                "Each server has a switch. It applies to that project (the whole repository, also its worktrees).",
                "It only affects new sessions: press **Restart to Apply** to restart this one, keeping its conversation.",
            ]),
            .text("It is the same switch as `/mcp` inside Claude Code; Terminaly just puts it one click away."),
            .heading("Installed, but off until needed"),
            .text("Claude Code starts a server installed for all projects in every project. To keep one installed and off by default:"),
            .bullets([
                "**Settings → Agents → MCP servers** and switch it off there.",
                "From then on, Terminaly switches it off the first time it starts a Claude session in each project.",
                "When you need it somewhere, switch it on in that session's menu. Your choice for that project is kept.",
            ]),
            .heading("Where each server comes from"),
            .keys([
                ["All projects", "Installed with `claude mcp add --scope user`."],
                ["This project", "Installed only for this project."],
                [".mcp.json", "Declared in the repository, shared with your team."],
                ["Plugin", "Comes with a Claude Code plugin."],
            ]),
            .note("Connectors added on claude.ai are remote and do not appear here. Off-by-default only applies to sessions started from Terminaly or its web page, not to a `claude` you run in another terminal."),
        ]),

        HelpTopic(id: "web", title: "From the browser or the phone", icon: "globe", blocks: [
            .text("Terminaly can serve a web page with your sessions, to check on your agents from another computer or your phone."),
            .heading("Turn it on"),
            .bullets([
                "**Settings → Web** and enable it.",
                "Open the address shown there on the other device. It carries an access token; anyone with the link can use your sessions. **Set Password…** replaces the token with a password of your own (12 characters or more), to keep in a password manager.",
                "**Passkeys** (optional): open the page over HTTPS and choose **Passkeys…** in the menu of its title. From the first one on, signing in needs the password and Face ID, Touch ID or a security key. **Settings → Web** lists them and the signed-in browsers, and signs any of them out.",
            ]),
            .heading("What you can do there"),
            .bullets([
                "See every session with its status and what it is doing, and use its terminal.",
                "On a computer, see one, two or four sessions at once. The **Open** column on the right has every running session: click one to open it in the active window, or drag it onto another.",
                "Allow or deny permissions.",
                "Start, stop, pause, restart and resume sessions.",
                "Add a project or open a terminal in your home folder (the **+** at the top), and delete a session (its menu; it asks first). The app applies it at once, or when it next opens.",
                "Switch MCP servers for a Claude session.",
                "See memory and CPU per session.",
                "Dictate into a session with the microphone button: while it listens, choose OpenRouter (needs a key) or TinyASR (free, on this Mac, after a 34 MB download). Settings: **…** on a running session, **Voice Dictation…**. Browsers only allow the microphone over HTTPS or at `http://localhost:7878` on this Mac.",
                "See your workspaces with their colors, create one and move projects between them (drag a project onto a workspace icon, or its **…** menu). The app shows the change at once, or when it opens.",
                "Switch between several Macs: the menu at the top left of the page, **Add machine…**. Each of the others must allow that page's address in its own **Settings → Web → Other machines**.",
            ]),
            .note("The page is plain HTTP, without encryption: use it only on your home network or through a VPN. Never expose its port to the internet."),
        ]),

        HelpTopic(id: "trouble", title: "Memory and problems", icon: "stethoscope", blocks: [
            .heading("How much each session uses"),
            .text("The foot of the sidebar shows the total memory and CPU. Click it for the list by session, with buttons to pause or stop each one and **Pause Idle Sessions**."),
            .bullets([
                "**Pause** frees CPU, not memory.",
                "**Stop** frees memory. Resume the conversation later.",
                "Switching off MCP servers you do not use is what saves the most memory per session.",
            ]),
            .heading("A session stays on “Starting”, or nothing responds"),
            .text("**Settings → General → Restart Session Host…**. It stops every session and resumes the agents that have a saved conversation. Away from the Mac, the web page does the same: **Restart Session Service…** in its resources panel."),
            .heading("After an update"),
            .text("The background service keeps running the old version until it is restarted. Use the same button when it suits you: running agents are stopped and resumed."),
            .heading("An agent's status is wrong"),
            .text("Check that its hooks are installed in **Settings → Agents**. Codex ignores new hooks until you approve them with `/hooks` inside Codex."),
            .heading("Updates fail"),
            .text("**Settings → General** has a button to open the update log, which says why."),
        ]),
    ]

    // MARK: Spanish

    private static let es: [HelpTopic] = [
        HelpTopic(id: "start", title: "Primeros pasos", icon: "sparkles", blocks: [
            .text("Terminaly ejecuta agentes de línea de comandos (Claude Code, Codex, opencode) y shells normales, unos junto a otros, y te dice cuál está trabajando, cuál ha terminado y cuál te espera."),
            .heading("Tres niveles"),
            .bullets([
                "**Espacio de trabajo**: un grupo de proyectos con su color y su distribución de paneles. Cambia de uno a otro con los puntos del pie de la barra lateral.",
                "**Proyecto**: una carpeta de tu Mac. Añade uno con **⌘O**.",
                "**Sesión**: un agente o una shell en la carpeta de un proyecto. Abre una con **⌘T** o con el **+** del proyecto.",
                "**Sin proyecto**: **⇧⌘T** abre un terminal en tu carpeta de usuario que no pertenece a ningún proyecto. Salen al final, en todos los espacios.",
            ]),
            .heading("Para empezar"),
            .bullets([
                "Añade un proyecto (**⌘O**) y elige su carpeta.",
                "Pulsa el **+** del proyecto y elige un preset: Shell, Claude o Codex. Añade los tuyos en **Ajustes → Presets**.",
                "Abre **Ajustes → Agentes** e instala los hooks de los agentes que uses. Con hooks, Terminaly sabe exactamente cuándo un agente acaba un turno o pide permiso. Sin ellos lo deduce de lo que sale por el terminal.",
            ]),
            .heading("Qué significan los colores"),
            .keys([
                ["Azul", "Trabajando. La línea bajo el nombre dice qué hace: «Edit AppStore.swift», «Bash: npm test»."],
                ["Verde", "Listo: ha terminado el turno."],
                ["Ámbar", "Pide tu respuesta: un permiso o una pregunta."],
                ["Violeta", "En pausa."],
                ["Gris", "Detenida o arrancando."],
            ]),
            .note("Las sesiones no viven en la app sino en un pequeño servicio en segundo plano (`tly`). Puedes cerrar Terminaly y tus agentes siguen trabajando. Ábrela otra vez y ahí están todos."),
        ]),

        HelpTopic(id: "sessions", title: "Sesiones", icon: "terminal", blocks: [
            .text("Todo lo que puedes hacer con una sesión está en su menú **…** (o con clic derecho) en la barra lateral."),
            .heading("Poner en marcha y parar"),
            .keys([
                ["Pausar / Continuar", "Congela los procesos. Libera CPU, no memoria."],
                ["Detener", "Termina el proceso y conserva la sesión. Libera su memoria."],
                ["Reanudar conversación", "Vuelve a arrancar un agente detenido en la misma conversación."],
                ["Reiniciar", "Lo detiene y lo arranca con una conversación nueva."],
                ["Limpiar contexto", "Envía al agente su propio comando de conversación nueva (`/clear` o `/new`)."],
            ]),
            .heading("Tenerlas ordenadas"),
            .keys([
                ["Renombrar…", "El nombre que sale en la barra lateral."],
                ["Fijar arriba", "La mantiene la primera de su proyecto."],
                ["Archivar", "La oculta sin borrarla."],
                ["Eliminar", "La borra. Su conversación ya no se puede reanudar desde Terminaly."],
                ["Abrir en un panel nuevo", "La muestra en un panel junto al actual."],
            ]),
            .heading("Cuando un agente pide permiso"),
            .text("La sesión se pone en ámbar y bajo su terminal aparece una barra con **Permitir** y **Denegar**. También recibes una notificación, y el icono de la barra de menús indica cuántas sesiones esperan, con los mismos dos botones."),
            .bullets([
                "**⌘J** salta a la siguiente sesión que pide respuesta, en cualquier espacio de trabajo.",
                "**⇧⌘F** filtra la barra lateral por nombre, proyecto, rama o estado.",
            ]),
            .heading("Un mismo prompt a varias sesiones"),
            .text("**⇧⌘B** abre **Enviar a sesiones…**. Escribe el prompt y marca las sesiones, o nómbralas en el texto con `@nombre`:"),
            .code("@api @web ejecuta los tests y dime qué falla"),
            .text("La sesión que tiene un diálogo de permiso abierto se salta, y se te dice cuál."),
            .heading("Worktrees y cambios"),
            .bullets([
                "**Nueva sesión en worktree…** (el **+** de un proyecto git) arranca el agente en su propia rama, en una carpeta junto al repositorio. Así varios agentes trabajan en el mismo proyecto sin pisarse.",
                "**Ver cambios…** lista los archivos que el agente ha cambiado y no ha confirmado, y los commits de su rama.",
                "**Quitar worktree…** borra la carpeta y conserva la rama. Se niega si hay cambios sin commit.",
            ]),
            .heading("Agentes en un sandbox"),
            .text("Donde está instalado Docker Sandboxes (`sbx`), el **+** de un proyecto ofrece también **Claude en un sandbox** y **Codex en un sandbox**: el agente corre en su propia máquina virtual pequeña y solo ve la carpeta de la sesión (su worktree, en una sesión con worktree)."),
            .bullets([
                "La sesión lleva la etiqueta **sandbox**. Arrancarla otra vez vuelve a entrar en el mismo sandbox; no crea otro.",
                "**Sandboxes…** en el menú **…** del proyecto lista los sandboxes del proyecto, para abrirlos, detenerlos o eliminarlos.",
                "Eliminar la sesión conserva el sandbox: ábrelo otra vez desde esa lista.",
                "Para los colores de estado y las notificaciones, instala el puente de estado una vez en **Ajustes → Agentes → Sandboxes**. Las sesiones en sandbox que arranquen después informan de su estado.",
            ]),
            .heading("Tareas programadas"),
            .text("Un proyecto puede tener tareas que se ejecutan solas: a una hora concreta, o cada día, cada semana o cada pocos minutos. No las escribes tú: pídeselo a un agente del proyecto («cada día laborable a las 9 revisa las dependencias», «despliega esto mañana a las 8») y él crea la tarea. Instala una vez la skill de programación en **Ajustes → Agentes → Tareas programadas** para que el agente sepa cómo."),
            .bullets([
                "Un proyecto con tareas muestra un **reloj** junto a su nombre, con cuántas están activas. Púlsalo, o elige **Tareas programadas…** en el menú **…** del proyecto.",
                "Cada tarea muestra su **propósito**, cuándo se ejecuta, qué ejecuta y su última ejecución. El **interruptor** la activa o la desactiva; **Ejecutar ahora** la arranca al momento; **Eliminar…** la quita.",
                "Cada ejecución arranca la sesión propia de la tarea en el proyecto, con la conversación limpia, y la detiene cuando el agente acaba su turno o el comando termina. Es siempre la misma sesión: su última respuesta queda ahí para leerla y **Reanudar** continúa la conversación. Una ejecución que espera un permiso sigue abierta hasta que respondas.",
                "Una ejecución se salta mientras la anterior sigue trabajando o espera un permiso. Si el agente necesita un permiso, recibes la notificación de siempre.",
                "Una tarea de una sola vez se queda en la lista, desactivada, después de ejecutarse.",
                "Las tareas se ejecutan también con Terminaly cerrado, mientras el Mac esté encendido. Tras el reposo, lo que haya vencido se ejecuta al despertar; lo que una tarea repetida se perdió con el Mac apagado no se recupera.",
            ]),
            .heading("Ideas"),
            .text("Un sitio donde apuntar lo que te gustaría hacer en un proyecto, y dárselo a un agente cuando quieras. Se abre con **Ideas…** en el menú **…** del proyecto; un proyecto con ideas abiertas muestra una **bombilla** junto a su nombre, con cuántas."),
            .bullets([
                "Escribe la idea en una línea o dos y **Añadir idea** (⌘↩). Su texto se puede editar después: se guarda al salir del campo. La misma lista está en la página web, así que una idea se puede apuntar desde el móvil.",
                "**Pulir** hace que un modelo lea el proyecto y convierta la idea en un encargo: objetivo, alcance, pasos y cómo comprobarlo. Puedes editar el encargo. Si la idea necesita una decisión tuya, el modelo pregunta: cada pregunta tiene su campo, y **Responder** las envía para que el modelo escriba el encargo.",
                "**Sigue desde la idea**: el campo de debajo recibe lo que digas después. Antes de lanzarla va al modelo, que vuelve a escribir el encargo teniéndolo en cuenta («más pequeño», «sin tocar la base de datos»). Después de lanzarla va al agente de la idea, que sigue con su conversación aunque su sesión se hubiera detenido. Lo que dijiste y lo que informó el agente quedan debajo de la idea.",
                "**Lanzar** arranca un agente con el encargo (o con la idea tal cual) en su propia rama y worktree. Hace commit ahí, no hace push ni merge, y su sesión se detiene al acabar el turno.",
                "La idea dice entonces **En marcha**, **Pide respuesta** (un permiso, o una pregunta que el agente hace en su terminal antes de arrancar, como si confías en la carpeta: respóndela en la sesión) o **Por revisar**, con los commits y archivos que tiene su rama. **Ver sesión** la abre. **Ver cambios…** enseña lo que hizo.",
                "**Fusionar…** fusiona su rama en la que tiene la carpeta del proyecto y quita su worktree, su rama y su sesión. No se hace push, y si no se fusiona limpiamente no cambia nada; el trabajo del agente debe estar en un commit y el proyecto no debe tener cambios sin commit. **Descartar…** elimina ese trabajo y conserva la idea. **Hecha** es para una idea resuelta de otra forma. Eliminar una idea conserva su sesión y su rama.",
            ]),
        ]),

        HelpTopic(id: "panes", title: "Paneles y espacios de trabajo", icon: "rectangle.split.2x1", blocks: [
            .text("La ventana puede mostrar varias sesiones a la vez. Cada espacio de trabajo recuerda su distribución."),
            .heading("Paneles"),
            .keys([
                ["⌘D", "Dividir a la derecha."],
                ["⇧⌘D", "Dividir abajo."],
                ["⌘↩", "Ampliar el panel a toda la ventana, y volver."],
                ["⌘W", "Cerrar el panel. La sesión sigue en marcha."],
            ]),
            .text("Haz clic en una sesión de la barra lateral para verla en el panel que tiene el foco."),
            .heading("Espacios de trabajo"),
            .keys([
                ["⇧⌘N", "Nuevo espacio de trabajo."],
                ["⌥⌘→  ⌥⌘←", "Espacio siguiente y anterior."],
                ["⌥⌘1 … ⌥⌘9", "Ir a un espacio por su posición."],
            ]),
            .text("Haz clic en el nombre del espacio, arriba en la barra lateral, para renombrarlo o cambiar su icono y su color. Para mover un proyecto a otro espacio, usa el menú **…** del proyecto."),
        ]),

        HelpTopic(id: "shortcuts", title: "Atajos de teclado", icon: "keyboard", blocks: [
            .heading("Sesiones"),
            .keys([
                ["⌘T", "Nueva sesión con el primer preset."],
                ["⇧⌘T", "Terminal en tu carpeta de usuario, sin proyecto."],
                ["⌘K", "Paleta de comandos: todas las acciones, por nombre."],
                ["⌘]  ⌘[", "Sesión siguiente y anterior."],
                ["⌘J", "Siguiente sesión que pide respuesta."],
                ["⇧⌘F", "Filtrar la barra lateral."],
                ["⇧⌘B", "Enviar un prompt a varias sesiones."],
                ["⇧⌘⌫", "Archivar la sesión."],
                ["⌘F", "Buscar en el terminal."],
            ]),
            .heading("Proyectos y espacios de trabajo"),
            .keys([
                ["⌘O", "Añadir un proyecto."],
                ["⇧⌘O", "Crear una carpeta de proyecto nueva."],
                ["⇧⌘N", "Nuevo espacio de trabajo."],
                ["⌥⌘→  ⌥⌘←", "Espacio siguiente y anterior."],
                ["⌥⌘1 … ⌥⌘9", "Espacio por posición."],
            ]),
            .heading("Paneles"),
            .keys([
                ["⌘D", "Dividir a la derecha."],
                ["⇧⌘D", "Dividir abajo."],
                ["⌘↩", "Ampliar el panel."],
                ["⌘W", "Cerrar el panel."],
            ]),
            .heading("App"),
            .keys([
                ["⌘,", "Ajustes."],
                ["⌘?", "Esta ayuda."],
            ]),
        ]),

        HelpTopic(id: "cli", title: "El comando tly", icon: "chevron.left.forwardslash.chevron.right", blocks: [
            .text("`tly` es el comando que ejecuta las sesiones. Puedes usarlo desde cualquier terminal y desde scripts, y un agente también: así funcionan los swarms. Dentro de una sesión de Terminaly está siempre en el `PATH`."),
            .heading("Ver y arrancar"),
            .keys([
                ["tly ls", "Lista las sesiones con su estado."],
                ["tly new --cwd DIR --command claude", "Arranca una sesión. Imprime su id."],
                ["  --title NOMBRE", "El nombre que sale en Terminaly."],
                ["  --prompt TEXTO", "Primer prompt para el agente."],
                ["  --worktree RAMA", "La ejecuta en un worktree de git en esa rama."],
                ["tly new --sandbox --agent claude", "Ejecuta el agente en un sandbox de Docker. `--name`, `--memory` y `--cpus` son opcionales."],
                ["tly sandbox ls", "Los sandboxes de los proyectos. También `tly sandbox stop NOMBRE` y `rm NOMBRE`."],
                ["tly cron add --title T --purpose MOTIVO --schedule \"0 9 * * 1-5\" --prompt TEXTO", "Programa una tarea en el proyecto: un agente (`--command`, por defecto `claude`) con ese prompt. `--at \"2026-12-07 09:00\"` o `--in 30m` la ejecutan una sola vez."],
                ["tly cron ls", "Las tareas programadas del proyecto (`--all`: de todos). También `tly cron enable ID`, `disable`, `run` y `rm`."],
                ["tly idea add TEXTO", "Apunta una idea en el proyecto de esta carpeta. `tly idea ls` las lista; `tly idea polish ID`, `launch`, `say ID TEXTO`, `merge`, `discard`, `done` y `rm` hacen lo que los botones, y `show ID` imprime su encargo y lo que se dijo."],
            ]),
            .heading("Hablar con una sesión"),
            .keys([
                ["tly send ID texto --enter", "Escribe el texto en ella y pulsa Enter."],
                ["tly ask ID texto", "Envía un prompt, espera el turno e imprime la respuesta."],
                ["tly result ID", "La respuesta de su último turno terminado."],
                ["tly wait ID…", "Espera a que las sesiones estén listas o pidan respuesta. `--any` vuelve con la primera."],
                ["tly logs ID --lines 80", "Su salida reciente."],
                ["tly attach ID", "La usa desde este terminal. Sal con `Ctrl-\\`."],
            ]),
            .heading("Parar"),
            .keys([
                ["tly pause ID · tly resume ID", "Congelar y continuar."],
                ["tly kill ID", "Termina su proceso. `--tree` incluye a sus workers."],
                ["tly rm ID", "La termina y la olvida."],
                ["tly shutdown", "Para el servicio y todas las sesiones."],
            ]),
            .text("Un id se puede acortar a sus primeros caracteres, mientras sea único."),
            .heading("Ejemplo"),
            .text("Arrancar un agente con una tarea, esperarlo y leer lo que responde:"),
            .code("id=$(tly new --cwd ~/code/tienda --command claude --title \"Tests\" \\\n  --prompt \"Ejecuta los tests y lista los que fallan.\")\ntly wait $id --timeout 600\ntly result $id"),
            .note("`tly ask` acaba con estado 0 si el agente respondió, 2 si pide tu respuesta (no se envía nada mientras hay un permiso pendiente) y 3 si se agota el tiempo."),
        ]),

        HelpTopic(id: "swarm", title: "Swarm: agentes que lanzan agentes", icon: "square.grid.2x2", blocks: [
            .text("Un swarm es un agente, el jefe, que reparte una tarea grande entre varios workers. Cada worker es una sesión normal en su propia rama y carpeta. El jefe les da el encargo, espera, lee sus informes, revisa los cambios y los fusiona."),
            .heading("Prepararlo"),
            .bullets([
                "**Ajustes → Agentes → Swarm → Instalar skill**. Enseña a Claude Code y a opencode cómo hacerlo.",
                "Instala en la misma página los hooks de tu agente: el jefe necesita saber cuándo ha terminado un worker.",
                "**Workers por sesión** fija cuántos pueden estar en marcha a la vez (6 por defecto).",
            ]),
            .heading("Pedir uno"),
            .text("En una sesión de Claude dentro de un proyecto git, pídelo sin más:"),
            .code("Usa un swarm: un worker añade la exportación a CSV, otro la de PDF\ny un tercero escribe los tests de las dos. Revisa y fusiona cuando acaben."),
            .text("o llama a la skill directamente:"),
            .code("/terminaly-swarm migra los tres clientes de la API al SDK nuevo, un worker cada uno"),
            .heading("Qué ves"),
            .bullets([
                "Los workers salen anidados bajo el jefe, con un resumen de sus estados. Haz clic en el resumen para plegarlos.",
                "**Ver swarm** (menú del jefe) coloca al jefe y a sus workers en una rejilla. **Volver a los paneles** te devuelve a lo que tenías.",
                "**Ver cambios…** en un worker enseña lo que ha cambiado antes de fusionarlo.",
                "Un worker que pide un permiso se pone en ámbar como cualquier sesión: respondes tú, no el jefe.",
                "**Quitar workers terminados…** retira los que han acabado, con sus worktrees.",
            ]),
            .heading("Cuándo compensa"),
            .text("Solo con partes independientes: archivos distintos y nada por decidir entre ellas. Cada worker es un agente entero y su trabajo hay que revisarlo. Lo normal son de dos a cuatro. Una tarea pequeña o muy trabada la hace antes un solo agente."),
            .heading("A mano"),
            .text("La skill solo usa `tly`. Esto es lo que hace el jefe, y puedes hacerlo tú:"),
            .code("# 1. Arranca los workers, cada uno en su rama, con un encargo que se entienda solo\na=$(tly new --command claude --worktree swarm/csv --title \"Exportar CSV\" \\\n  --prompt \"Añade la exportación a CSV en reports/. Ejecuta npm test. Haz commit en esta rama, sin push. Acaba con un informe corto.\")\nb=$(tly new --command claude --worktree swarm/pdf --title \"Exportar PDF\" \\\n  --prompt \"Añade la exportación a PDF en reports/. Ejecuta npm test. Haz commit en esta rama, sin push. Acaba con un informe corto.\")\n\n# 2. Espera y lee los informes\ntly wait $a $b --timeout 540\ntly result $a\ntly result $b\n\n# 3. Devuélvele el trabajo a uno si hace falta\ntly ask $a \"Falta la columna de fecha. Arréglalo e informa.\"\n\n# 4. Revisa y fusiona, una rama cada vez\ngit diff HEAD...swarm/csv\ngit merge swarm/csv\n\n# 5. Limpia\ntly rm $a"),
            .note("Los workers parten del último commit: no ven los cambios que no hayas confirmado. Un worker no puede lanzar workers. Detener, archivar o eliminar al jefe hace lo mismo con sus workers."),
        ]),

        HelpTopic(id: "mcp", title: "Servidores MCP", icon: "puzzlepiece.extension", blocks: [
            .text("Los servidores MCP dan a Claude Code herramientas extra: un navegador, una app de diseño, tu gestor de tareas. Cada uno es un proceso aparte en **cada** sesión, a menudo de 100 a 300 MB. Diez sesiones con cinco servidores cada una son mucha memoria para herramientas que casi ninguna usa."),
            .heading("Encenderlos y apagarlos por proyecto"),
            .bullets([
                "Abre el menú **…** de una sesión de Claude y despliega **Servidores MCP**.",
                "Cada servidor tiene su interruptor. Vale para ese proyecto (el repositorio entero, también sus worktrees).",
                "Solo afecta a sesiones nuevas: pulsa **Reiniciar para aplicar** para reiniciar esta, conservando su conversación.",
            ]),
            .text("Es el mismo interruptor que `/mcp` dentro de Claude Code; Terminaly solo lo deja a un clic."),
            .heading("Instalado, pero apagado hasta que haga falta"),
            .text("Claude Code arranca en todos los proyectos cualquier servidor instalado para todos. Para tener uno instalado y apagado por defecto:"),
            .bullets([
                "**Ajustes → Agentes → Servidores MCP** y apágalo ahí.",
                "Desde entonces, Terminaly lo apaga la primera vez que arranca una sesión de Claude en cada proyecto.",
                "Cuando lo necesites en uno, enciéndelo en el menú de esa sesión. Lo que elijas para ese proyecto se conserva.",
            ]),
            .heading("De dónde sale cada servidor"),
            .keys([
                ["Todos los proyectos", "Instalado con `claude mcp add --scope user`."],
                ["Este proyecto", "Instalado solo para este proyecto."],
                [".mcp.json", "Declarado en el repositorio, compartido con tu equipo."],
                ["Plugin", "Viene con un plugin de Claude Code."],
            ]),
            .note("Los conectores añadidos en claude.ai son remotos y no salen aquí. El apagado por defecto solo vale para sesiones arrancadas desde Terminaly o su página web, no para un `claude` que lances en otra terminal."),
        ]),

        HelpTopic(id: "web", title: "Desde el navegador o el móvil", icon: "globe", blocks: [
            .text("Terminaly puede servir una página web con tus sesiones, para vigilar a tus agentes desde otro ordenador o desde el móvil."),
            .heading("Activarlo"),
            .bullets([
                "**Ajustes → Web** y actívalo.",
                "Abre en el otro dispositivo la dirección que sale ahí. Lleva un token de acceso; quien tenga el enlace puede usar tus sesiones. **Establecer contraseña…** cambia el token por una contraseña tuya (12 caracteres o más), para guardarla en un gestor de contraseñas.",
                "**Passkeys** (opcional): abre la página por HTTPS y elige **Passkeys…** en el menú de su título. Desde la primera, para entrar hacen falta la contraseña y Face ID, Touch ID o una llave de seguridad. **Ajustes → Web** las enseña, junto con los navegadores con la sesión abierta, y cierra la de cualquiera.",
            ]),
            .heading("Qué puedes hacer ahí"),
            .bullets([
                "Ver todas las sesiones con su estado y lo que hacen, y usar su terminal.",
                "En un ordenador, ver una, dos o cuatro sesiones a la vez. La columna **Abiertas** de la derecha tiene todas las que están en marcha: haz clic en una para abrirla en la ventana activa, o arrástrala a otra.",
                "Permitir o denegar permisos.",
                "Iniciar, detener, pausar, reiniciar y reanudar sesiones.",
                "Añadir un proyecto o abrir un terminal en tu carpeta de usuario (el **+** de arriba), y eliminar una sesión (su menú; pregunta antes). La app lo aplica al momento, o cuando se abra.",
                "Encender y apagar servidores MCP de una sesión de Claude.",
                "Ver memoria y CPU por sesión.",
                "Dictar en una sesión con el botón del micrófono: mientras escucha, elige OpenRouter (necesita una clave) o TinyASR (gratis, en este Mac, tras descargar 34 MB). Ajustes: **…** en una sesión en marcha, **Dictado por voz…**. Los navegadores solo permiten el micrófono por HTTPS o en `http://localhost:7878` en este Mac.",
                "Ver tus espacios de trabajo con sus colores, crear uno y mover proyectos entre ellos (arrastra un proyecto hasta el icono de un espacio, o su menú **…**). La app enseña el cambio al momento, o al abrirse.",
                "Cambiar entre varios Macs: el menú de arriba a la izquierda de la página, **Añadir máquina…**. Cada uno de los demás tiene que permitir la dirección de esa página en sus propios **Ajustes → Web → Otras máquinas**.",
            ]),
            .note("La página va por HTTP, sin cifrar: úsala solo en tu red de casa o por VPN. Nunca abras su puerto a internet."),
        ]),

        HelpTopic(id: "trouble", title: "Memoria y problemas", icon: "stethoscope", blocks: [
            .heading("Cuánto gasta cada sesión"),
            .text("El pie de la barra lateral muestra la memoria y la CPU totales. Haz clic para ver la lista por sesión, con botones para pausar o detener cada una y **Pausar sesiones inactivas**."),
            .bullets([
                "**Pausar** libera CPU, no memoria.",
                "**Detener** libera memoria. Reanuda la conversación después.",
                "Apagar los servidores MCP que no usas es lo que más memoria ahorra por sesión.",
            ]),
            .heading("Una sesión se queda en «Arrancando», o nada responde"),
            .text("**Ajustes → General → Reiniciar el servicio de sesiones…**. Detiene todas las sesiones y reanuda los agentes que tienen conversación guardada. Lejos del Mac, la página web hace lo mismo: **Reiniciar el servicio de sesiones…** en su panel de recursos."),
            .heading("Tras una actualización"),
            .text("El servicio en segundo plano sigue con la versión antigua hasta que se reinicia. Usa el mismo botón cuando te venga bien: los agentes en marcha se detienen y se reanudan."),
            .heading("El estado de un agente no es el correcto"),
            .text("Comprueba que sus hooks están instalados en **Ajustes → Agentes**. Codex ignora los hooks nuevos hasta que los apruebas con `/hooks` dentro de Codex."),
            .heading("Falla la actualización"),
            .text("**Ajustes → General** tiene un botón para abrir el registro de actualizaciones, que dice por qué."),
        ]),
    ]
}
