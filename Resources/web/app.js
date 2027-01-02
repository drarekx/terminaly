// Terminaly web client. Speaks the daemon's own frame protocol over a WebSocket:
// one binary message = one frame [UInt32 BE length][UInt8 kind][payload]. `tly web` authenticates
// the socket and filters requests. Starting sessions is a text command to the bridge ("start",
// "new"): the page names a saved session or a preset, and the bridge takes the command from the Mac.
(() => {
  "use strict";

  const KIND_JSON = 1, KIND_OUTPUT = 2, KIND_INPUT = 3;
  const encoder = new TextEncoder();
  const decoder = new TextDecoder();
  const $ = (id) => document.getElementById(id);

  // MARK: Strings

  const strings = {
    en: {
      loginHelp: "Enter the access token or password from Terminaly → Settings → Web on your Mac.",
      tokenPlaceholder: "Access token or password", connect: "Connect", logout: "Sign out", help: "Help", sessions: "Sessions",
      empty: "Pick a session.", noSessions: "No projects yet. Add one with the + button above.",
      permission: "Needs your permission", allow: "Allow", deny: "Deny", pause: "Pause", resume: "Resume",
      machine: "Machine", addMachine: "Add machine…", addMachineTitle: "Add machine", removeMachine: "Remove “{name}”…",
      confirmRemoveMachine: "Remove “{name}” from this browser? Its sessions keep running.",
      addMachineHelp: "Paste the other machine's link from Terminaly → Settings → Web (Copy Link with Token), or its address and token.",
      machineAllow: "On that machine, allow the address of this page first, in Settings → Web → Other machines (on a server, `tly web pages add`):",
      machineLink: "Link or address", machineToken: "Token, if not in the link", machineName: "Name (optional)",
      machineBadLink: "That is not a web address.", machineNoToken: "The token or password is missing.",
      machineNeedsHTTPS: "This page is on HTTPS, so the browser only lets it reach machines on HTTPS.",
      machineConnecting: "Connecting to {name}…",
      machineUnreachable: "Cannot connect to {name} ({origin}). Check that it is on and on the same network or VPN, and that its Settings → Web → Other machines (on a server, `tly web pages`) allows {here}. Still trying.",
      passkeys: "Passkeys", passkeyUse: "Continue with passkey", passkeyAsk: "Now confirm with your passkey.",
      passkeyFailed: "The passkey was not accepted or was cancelled.", passkeyTimeout: "It took too long. Enter the password again.",
      passkeyElsewhere: "There is no passkey for this address. Open the page at {hosts}, or allow one sign-in without passkey in Terminaly → Settings → Web on your Mac.",
      passkeyDamaged: "Nobody can sign in: the passkeys file is damaged. Reset it in Terminaly → Settings → Web on your Mac.",
      signedOut: "This browser's session has ended. Sign in again.",
      passkeyAbout: "With a passkey, signing in needs the password and also Face ID, Touch ID or a security key.",
      passkeyFirst: "Adding the first one signs out every other browser. From then on this Mac can only be entered from addresses that have a passkey: http:// addresses stop working.",
      passkeyAdd: "Add passkey", passkeyInsecure: "Passkeys need this page to be open over HTTPS, at an address with a name.",
      passkeyNotAdded: "The passkey was not added.", passkeyManage: "They are removed in Terminaly → Settings → Web on your Mac.",
      passkeyNone: "None yet: the password is enough.", passkeyHere: "this address",
      badToken: "That token or password is not valid.", reconnecting: "Reconnecting…",
      starting: "Starting", working: "Working", idle: "Ready", needsInput: "Needs input", paused: "Paused", exited: "Exited",
      stopped: "Stopped", shell: "Shell", workspace: "Workspace", allWorkspaces: "All workspaces", workspaces: "Workspaces",
      newWorkspace: "New workspace", workspaceName: "Name", workspaceIcon: "Icon", workspaceColor: "Color", create: "Create",
      addNew: "New terminal or project", homeShell: "Terminal in your home folder", noProject: "No project", moveToWorkspace: "Move to workspace", otherFolders: "Other folders", nNeedInput: "{n} need input",
      emptyWorkspace: "No projects in this workspace. Add one with the + button above, or move one here from its … menu.",
      oneProject: "1 project", nProjects: "{n} projects", nRunning: "{n} running",
      blue: "Blue", purple: "Purple", pink: "Pink", red: "Red", orange: "Orange", yellow: "Yellow", green: "Green", gray: "Gray",
      stoppedBar: "This session is stopped", startFresh: "Start Fresh", resumeConversation: "Resume Conversation",
      start: "Start", newSession: "New session", newIn: "New session in", startFailed: "Could not start the session",
      stoppedEmpty: "Start it again to keep working.",
      open: "Open", restart: "Restart", stop: "Stop", continue: "Continue", moreActions: "More actions", pinned: "Pinned",
      expand: "Expand", collapse: "Collapse",
      resources: "Resources", resourcesHelp: "Sessions and resource usage", memory: "Memory",
      oneSession: "1 session", nSessions: "{n} sessions", runningPaused: "{r} running · {p} paused",
      noRunning: "No running sessions", host: "Session host (tly)",
      pauseIdle: "Pause idle sessions ({n})",
      addProject: "Add project", addProjectHelp: "Folder on the Mac where its sessions will start. It goes to the workspace shown here. A new folder is created if you confirm.",
      confirmCreateFolder: "This folder does not exist. Create it?",
      projectNamePlaceholder: "Name (optional)", add: "Add", cancel: "Cancel", search: "Search projects and sessions", noResults: "Nothing found", paste: "Paste", pasteTitle: "Paste text", pasteHelp: "Paste or dictate the text here, then send it to the terminal. Enter is not pressed for you.", pasteSend: "Send to Terminal",
      deleteSession: "Delete",
      confirmDelete: "Delete “{title}”? It is removed from Terminaly on the Mac too, and its conversation can no longer be resumed from there.",
      confirmDeleteRunning: "It is running and will be stopped.",
      confirmDeleteWorkers: "Its workers ({n}) are deleted with it.",
      restartHost: "Restart Session Service…",
      confirmRestartHost: "Restart the session service? It loads the new version after an update. Running sessions that will be stopped: {n}. Agents with a saved conversation are resumed afterwards; the rest stay stopped.",
      restartingHost: "Restarting the session service…", restartFailed: "The session service could not be restarted",
      confirmStop: "Stop “{title}”? It is working or waiting for your answer. A saved conversation can be resumed later.",
      openSessions: "Open", noneOpen: "Nothing is running.", windowsShown: "Windows on screen", oneWindow: "One window", nWindows: "{n} windows",
      zoomWindow: "Enlarge this window", unzoomWindow: "Back to {n} windows", peekAgent: "Runs", peekBranch: "Branch", peekSince: "Started", peekUsage: "Usage", foldSidebar: "Fold the list", unfoldSidebar: "Unfold the list", foldWindows: "Fold the column", unfoldWindows: "Unfold the column",
      sidebarWidth: "List width", sidebarWidthHelp: "Drag to change the width of the list. Double-click to restore it.",
      resizedBar: "Sized for another screen", fitHere: "Fit Here",
      resourcesNote: "Pausing stops all CPU use and keeps the session as it is; its memory stays allocated. To free memory, stop the session: Claude conversations can be resumed later.",
      dismiss: "Dismiss",
      mcp: "MCP servers", mcpNone: "No MCP servers in this folder.", mcpLoading: "Loading…",
      mcpRestart: "Restart to apply", mcpNote: "Applies when the session restarts.", mcpNoteStopped: "Applies the next time the session starts.",
      mcpUser: "All projects", mcpLocal: "This project", mcpPlugin: "Plugin {name}", on: "On", off: "Off",
      mcpBusy: "Claude Code is using its settings file. Try again.", mcpFailed: "Could not change the server.",
      sandbox: "sandbox", sandboxes: "Sandboxes…", sandboxesTitle: "Sandboxes · {name}", inSandbox: "{agent} in a sandbox",
      sandboxNone: "No sandboxes in this project. Create one with + → “in a sandbox”.",
      sandboxFailed: "Could not reach the sandboxes", sbRunning: "Running", sbStopped: "Stopped",
      sandboxSession: "session: {title}", sandboxNoSession: "no session", sbDelete: "Delete", close: "Close",
      projectActions: "Project actions",
      crons: "Scheduled tasks…", cronsTitle: "Scheduled tasks · {name}", cronsCount: "Scheduled tasks: {n} on",
      cronsNone: "No scheduled tasks in this project. Ask an agent in it to do something at a given time, or every so often: it creates the task with `tly cron add`.",
      cronsNote: "Each run starts the task's session in the project, with a clean conversation, and stops it when it is done. Tasks run while the session host is up.",
      cronsOld: "The session host running now is older than this page and knows nothing about scheduled tasks. Restart it to use them.",
      cronFailed: "Could not change the task", cronOn: "Run “{title}” on schedule",
      cronRun: "Run Now", cronShow: "Show Session", cronDelete: "Delete…",
      ideas: "Ideas…", ideasTitle: "Ideas · {name}", ideasCount: "Ideas: {n} open",
      ideasNote: "Write an idea down in a line or two. Polish has a model turn it into a brief. Launch starts an agent on it in its own branch: it commits there and stops. Go on with either from the idea, then merge its branch or discard it.",
      ideasOld: "The session host running now is older than this page and knows nothing about ideas. Restart it to use them.",
      ideaNew: "New idea for this project", ideaAdd: "Add Idea", ideaFailed: "Could not change the idea",
      ideaText: "Idea", ideaBrief: "Brief for the agent", ideaQuestions: "The model asks before writing the brief:",
      ideaAnswer: "Your answer", ideaAnswerSend: "Answer", ideaSend: "Send",
      ideaSayModel: "Tell the model what to change…", ideaSayAgent: "Tell its agent what is next…",
      ideaMerge: "Merge…", ideaDiscard: "Discard…", ideaMerged: "Merged into {branch}", ideaThreadAll: "Show everything said",
      confirmIdeaMerge: "Merge “{title}” into the project? Its branch is merged into the one the project's folder is on, and its worktree, its branch and its session are removed. Nothing is pushed. If it does not merge cleanly, nothing changes.",
      confirmIdeaDiscard: "Discard the work on “{title}”? Its worktree, its branch and its session are deleted, with everything the agent did. The idea stays. This cannot be undone.",
      ideaWho_me: "You", ideaWho_model: "Model", ideaWho_agent: "Agent",
      ideaCommits: "{n} commits", ideaFile: "1 file", ideaFiles: "{n} files", ideaUncommitted: "changes without a commit",
      ideaPolish: "Polish", ideaPolishAgain: "Polish Again", ideaLaunch: "Launch", ideaShow: "Show Session",
      ideaDone: "Done", ideaReopen: "Reopen", ideaDelete: "Delete…",
      confirmIdeaRemove: "Delete the idea “{title}”? Its session and its branch stay.",
      ideaState_new: "Written down", ideaState_polishing: "Polishing…", ideaState_ready: "Ready to launch",
      ideaState_launching: "Launching…", ideaState_running: "In progress", ideaState_needsInput: "Needs input",
      ideaState_review: "To review", ideaState_done: "Done", ideaState_merging: "Finishing…",
      confirmCronRemove: "Delete the scheduled task “{title}”? It will not run again. Its session stays.",
      cronOnce: "Once, {when}", cronEveryMinute: "Every minute", cronEveryMinutes: "Every {n} minutes",
      cronHourly: "Every hour at minute {n}", cronEveryHours: "Every {n} hours", cronDaily: "Every day at {time}",
      cronWeekdays: "Weekdays at {time}", cronWeekends: "Weekends at {time}", cronWeekly: "Every {day} at {time}",
      cronMonthly: "Day {n} of every month at {time}",
      cronNext: "next {when}", cronLast: "last run {when}", cronRuns: "runs: {n}", cronOff: "off", cronLastError: "Last run: {error}",
      save: "Save", voiceDictate: "Dictate", voiceMenu: "Voice Dictation…", voiceTitle: "Voice dictation", voiceDone: "Done",
      voiceHelp: "What you say is sent to OpenRouter, turned into text and typed into the open session. Enter is not pressed for you.",
      voiceHelpLocal: "What you say is turned into text on the Mac, without leaving it, and typed into the open session. Enter is not pressed for you. Free and quick, but it mishears technical words in another language.",
      voiceEngine: "Transcribe with", voiceLocalName: "TinyASR (on the Mac)", voiceNoKeyYet: "no key", voiceToDownload: "download 34 MB",
      voiceDownload: "Download Model (34 MB)", voiceDownloading: "Downloading the model… {p}%", voiceReady: "Model downloaded.",
      voiceDownloadFailed: "Could not download the model", voiceNeedsModel: "Download the TinyASR model first.",
      voiceKey: "OpenRouter key", voiceKeySaved: "Saved. Type another to replace it", voiceForget: "Remove the saved key",
      confirmVoiceForget: "Remove the OpenRouter key saved on the Mac?",
      voicePlain: "The key is kept on the Mac. This page is not encrypted (HTTP), so save it from the Mac itself or on a network you trust.",
      voiceModel: "Model", voiceLanguage: "Language", voiceAuto: "Detect it",
      voiceInsecure: "Browsers only allow the microphone on HTTPS pages or on the same computer. Open {url} on the Mac, or put this page behind HTTPS. On a phone, meanwhile: Paste, then the microphone of the keyboard.",
      voiceNoRecorder: "This browser cannot record audio.",
      voiceTest: "Test Voice", voiceTestStop: "Stop and Transcribe", voiceTestTook: "{took} s to transcribe",
      voiceCost: "cost ${cost}", voiceListening: "Listening…", voiceWorking: "Transcribing…",
      voiceDenied: "The browser has no permission to use the microphone.", voiceNoMic: "No microphone found.",
      voiceNothing: "Nothing was heard.", voiceFailed: "Could not transcribe", voiceNeedsKey: "Add your OpenRouter key first.",
      voiceLost: "The connection was lost while transcribing.",
      confirmSandboxRemove: "Delete the sandbox “{name}”? Everything inside it that is not in the project folder is lost.",
    },
    es: {
      loginHelp: "Escribe el token de acceso o la contraseña de Terminaly → Ajustes → Web de tu Mac.",
      tokenPlaceholder: "Token de acceso o contraseña", connect: "Conectar", logout: "Cerrar sesión", help: "Ayuda", sessions: "Sesiones",
      empty: "Elige una sesión.", noSessions: "Aún no hay proyectos. Añade uno con el botón + de arriba.",
      permission: "Necesita tu permiso", allow: "Permitir", deny: "Denegar", pause: "Pausar", resume: "Reanudar",
      machine: "Máquina", addMachine: "Añadir máquina…", addMachineTitle: "Añadir máquina", removeMachine: "Quitar «{name}»…",
      confirmRemoveMachine: "¿Quitar «{name}» de este navegador? Sus sesiones siguen en marcha.",
      addMachineHelp: "Pega el enlace de la otra máquina, de Terminaly → Ajustes → Web (Copiar enlace con token), o su dirección y su token.",
      machineAllow: "Antes, en esa máquina, permite la dirección de esta página en Ajustes → Web → Otras máquinas (en un servidor, `tly web pages add`):",
      machineLink: "Enlace o dirección", machineToken: "Token, si no va en el enlace", machineName: "Nombre (opcional)",
      machineBadLink: "Eso no es una dirección web.", machineNoToken: "Falta el token o la contraseña.",
      machineNeedsHTTPS: "Esta página va por HTTPS y el navegador solo le deja llegar a máquinas con HTTPS.",
      machineConnecting: "Conectando con {name}…",
      machineUnreachable: "No se puede conectar con {name} ({origin}). Comprueba que está encendida y en la misma red o VPN, y que en sus Ajustes → Web → Otras máquinas (en un servidor, `tly web pages`) está permitida {here}. Se sigue intentando.",
      passkeys: "Passkeys", passkeyUse: "Continuar con passkey", passkeyAsk: "Confirma ahora con tu passkey.",
      passkeyFailed: "La passkey no se ha aceptado o se ha cancelado.", passkeyTimeout: "Ha tardado demasiado. Escribe la contraseña otra vez.",
      passkeyElsewhere: "No hay ninguna passkey para esta dirección. Abre la página en {hosts}, o permite una entrada sin passkey en Terminaly → Ajustes → Web de tu Mac.",
      passkeyDamaged: "Nadie puede entrar: el archivo de las passkeys está dañado. Restablécelo en Terminaly → Ajustes → Web de tu Mac.",
      signedOut: "La sesión de este navegador ha terminado. Entra otra vez.",
      passkeyAbout: "Con una passkey, para entrar hacen falta la contraseña y además Face ID, Touch ID o una llave de seguridad.",
      passkeyFirst: "Al añadir la primera se cierra la sesión en todos los demás navegadores. Desde entonces solo se entra en este Mac desde direcciones que tengan passkey: las http:// dejan de funcionar.",
      passkeyAdd: "Añadir passkey", passkeyInsecure: "Las passkeys necesitan que esta página esté abierta por HTTPS, en una dirección con nombre.",
      passkeyNotAdded: "La passkey no se ha añadido.", passkeyManage: "Se quitan en Terminaly → Ajustes → Web de tu Mac.",
      passkeyNone: "Ninguna todavía: basta la contraseña.", passkeyHere: "esta dirección",
      badToken: "El token o la contraseña no son válidos.", reconnecting: "Reconectando…",
      starting: "Arrancando", working: "Trabajando", idle: "Listo", needsInput: "Pide respuesta", paused: "En pausa", exited: "Terminado",
      stopped: "Detenida", shell: "Shell", workspace: "Espacio de trabajo", allWorkspaces: "Todos los espacios", workspaces: "Espacios de trabajo",
      newWorkspace: "Nuevo espacio", workspaceName: "Nombre", workspaceIcon: "Icono", workspaceColor: "Color", create: "Crear",
      addNew: "Nuevo terminal o proyecto", homeShell: "Terminal en tu carpeta de usuario", noProject: "Sin proyecto", moveToWorkspace: "Mover al espacio", otherFolders: "Otras carpetas", nNeedInput: "{n} piden respuesta",
      emptyWorkspace: "No hay proyectos en este espacio. Añade uno con el botón + de arriba o trae uno desde su menú «…».",
      oneProject: "1 proyecto", nProjects: "{n} proyectos", nRunning: "{n} en marcha",
      blue: "Azul", purple: "Morado", pink: "Rosa", red: "Rojo", orange: "Naranja", yellow: "Amarillo", green: "Verde", gray: "Gris",
      stoppedBar: "Esta sesión está detenida", startFresh: "Empezar de cero", resumeConversation: "Reanudar conversación",
      start: "Iniciar", newSession: "Nueva sesión", newIn: "Nueva sesión en", startFailed: "No se ha podido iniciar la sesión",
      stoppedEmpty: "Iníciala de nuevo para seguir trabajando.",
      open: "Abrir", restart: "Reiniciar", stop: "Detener", continue: "Continuar", moreActions: "Más acciones", pinned: "Fijada",
      expand: "Desplegar", collapse: "Contraer",
      resources: "Recursos", resourcesHelp: "Sesiones y consumo de recursos", memory: "Memoria",
      oneSession: "1 sesión", nSessions: "{n} sesiones", runningPaused: "{r} en marcha · {p} en pausa",
      noRunning: "No hay sesiones en marcha", host: "Servicio de sesiones (tly)",
      pauseIdle: "Pausar sesiones inactivas ({n})",
      addProject: "Añadir proyecto", addProjectHelp: "Carpeta del Mac donde arrancarán sus sesiones. Va al espacio que se ve aquí. Si la carpeta es nueva, se crea al confirmar.",
      confirmCreateFolder: "Esta carpeta no existe. ¿Crearla?",
      projectNamePlaceholder: "Nombre (opcional)", add: "Añadir", cancel: "Cancelar", search: "Buscar proyectos y sesiones", noResults: "Sin resultados", paste: "Pegar", pasteTitle: "Pegar texto", pasteHelp: "Pega o dicta aquí el texto y envíalo al terminal. No se pulsa Enter por ti.", pasteSend: "Enviar al terminal",
      deleteSession: "Eliminar",
      confirmDelete: "¿Eliminar «{title}»? Se quita también de Terminaly en el Mac y su conversación ya no se podrá reanudar desde ahí.",
      confirmDeleteRunning: "Está en marcha y se detendrá.",
      confirmDeleteWorkers: "Sus workers ({n}) se eliminan con ella.",
      restartHost: "Reiniciar el servicio de sesiones…",
      confirmRestartHost: "¿Reiniciar el servicio de sesiones? Carga la versión nueva tras una actualización. Sesiones en marcha que se detendrán: {n}. Los agentes con conversación guardada se reanudan después; el resto queda detenido.",
      restartingHost: "Reiniciando el servicio de sesiones…", restartFailed: "No se pudo reiniciar el servicio de sesiones",
      confirmStop: "¿Detener «{title}»? Está trabajando o esperando tu respuesta. Si tiene conversación guardada, se puede reanudar después.",
      openSessions: "Abiertas", noneOpen: "No hay nada en marcha.", windowsShown: "Ventanas en pantalla", oneWindow: "Una ventana", nWindows: "{n} ventanas",
      zoomWindow: "Ampliar esta ventana", unzoomWindow: "Volver a {n} ventanas", peekAgent: "Ejecuta", peekBranch: "Rama", peekSince: "Arrancó", peekUsage: "Consumo", foldSidebar: "Plegar la lista", unfoldSidebar: "Desplegar la lista", foldWindows: "Plegar la columna", unfoldWindows: "Desplegar la columna",
      sidebarWidth: "Ancho de la lista", sidebarWidthHelp: "Arrastra para cambiar el ancho de la lista. Doble clic para restaurarlo.",
      resizedBar: "Ajustado a otra pantalla", fitHere: "Ajustar aquí",
      resourcesNote: "Pausar detiene todo el uso de CPU y deja la sesión tal cual; la memoria sigue ocupada. Para liberarla, detén la sesión: las conversaciones de Claude se pueden reanudar después.",
      dismiss: "Descartar",
      mcp: "Servidores MCP", mcpNone: "No hay servidores MCP en esta carpeta.", mcpLoading: "Cargando…",
      mcpRestart: "Reiniciar para aplicar", mcpNote: "Se aplica al reiniciar la sesión.", mcpNoteStopped: "Se aplica la próxima vez que arranque la sesión.",
      mcpUser: "Todos los proyectos", mcpLocal: "Este proyecto", mcpPlugin: "Plugin {name}", on: "Activado", off: "Desactivado",
      mcpBusy: "Claude Code está usando su archivo de ajustes. Inténtalo de nuevo.", mcpFailed: "No se ha podido cambiar el servidor.",
      sandbox: "sandbox", sandboxes: "Sandboxes…", sandboxesTitle: "Sandboxes · {name}", inSandbox: "{agent} en un sandbox",
      sandboxNone: "No hay sandboxes en este proyecto. Crea uno con + → «en un sandbox».",
      sandboxFailed: "No se ha podido consultar los sandboxes", sbRunning: "En marcha", sbStopped: "Detenido",
      sandboxSession: "sesión: {title}", sandboxNoSession: "sin sesión", sbDelete: "Eliminar", close: "Cerrar",
      projectActions: "Acciones del proyecto",
      crons: "Tareas programadas…", cronsTitle: "Tareas programadas · {name}", cronsCount: "Tareas programadas: {n} activas",
      cronsNone: "No hay tareas programadas en este proyecto. Pide a un agente del proyecto que haga algo a una hora concreta, o cada cierto tiempo: él crea la tarea con `tly cron add`.",
      cronsNote: "Cada ejecución arranca la sesión de la tarea en el proyecto, con la conversación limpia, y la detiene al acabar. Las tareas se ejecutan mientras el servicio de sesiones está en marcha.",
      cronsOld: "El servicio de sesiones en marcha es anterior a esta página y no conoce las tareas programadas. Reinícialo para usarlas.",
      cronFailed: "No se ha podido cambiar la tarea", cronOn: "Ejecutar «{title}» a su hora",
      cronRun: "Ejecutar ahora", cronShow: "Ver sesión", cronDelete: "Eliminar…",
      ideas: "Ideas…", ideasTitle: "Ideas · {name}", ideasCount: "Ideas: {n} abiertas",
      ideasNote: "Apunta una idea en una línea o dos. Pulir hace que un modelo la convierta en un encargo. Lanzar arranca un agente con él en su propia rama: hace commit ahí y se detiene. Sigue con cualquiera de los dos desde la idea y, al final, fusiona su rama o descártala.",
      ideasOld: "El servicio de sesiones en marcha es anterior a esta página y no conoce las ideas. Reinícialo para usarlas.",
      ideaNew: "Idea nueva para este proyecto", ideaAdd: "Añadir idea", ideaFailed: "No se ha podido cambiar la idea",
      ideaText: "Idea", ideaBrief: "Encargo para el agente", ideaQuestions: "El modelo pregunta antes de escribir el encargo:",
      ideaAnswer: "Tu respuesta", ideaAnswerSend: "Responder", ideaSend: "Enviar",
      ideaSayModel: "Dile al modelo qué cambiar…", ideaSayAgent: "Dile a su agente qué sigue…",
      ideaMerge: "Fusionar…", ideaDiscard: "Descartar…", ideaMerged: "Fusionada en {branch}", ideaThreadAll: "Mostrar todo lo dicho",
      confirmIdeaMerge: "¿Fusionar «{title}» en el proyecto? Su rama se fusiona en la que tiene la carpeta del proyecto, y se quitan su worktree, su rama y su sesión. No se hace push. Si no se fusiona limpiamente, no cambia nada.",
      confirmIdeaDiscard: "¿Descartar el trabajo de «{title}»? Se eliminan su worktree, su rama y su sesión, con todo lo que hizo el agente. La idea se queda. No se puede deshacer.",
      ideaWho_me: "Tú", ideaWho_model: "Modelo", ideaWho_agent: "Agente",
      ideaCommits: "{n} commits", ideaFile: "1 archivo", ideaFiles: "{n} archivos", ideaUncommitted: "cambios sin commit",
      ideaPolish: "Pulir", ideaPolishAgain: "Pulir otra vez", ideaLaunch: "Lanzar", ideaShow: "Ver sesión",
      ideaDone: "Hecha", ideaReopen: "Reabrir", ideaDelete: "Eliminar…",
      confirmIdeaRemove: "¿Eliminar la idea «{title}»? Su sesión y su rama se quedan.",
      ideaState_new: "Apuntada", ideaState_polishing: "Puliendo…", ideaState_ready: "Lista para lanzar",
      ideaState_launching: "Lanzando…", ideaState_running: "En marcha", ideaState_needsInput: "Pide respuesta",
      ideaState_review: "Por revisar", ideaState_done: "Hecha", ideaState_merging: "Terminando…",
      confirmCronRemove: "¿Eliminar la tarea programada «{title}»? No volverá a ejecutarse. Su sesión se queda.",
      cronOnce: "Una vez, {when}", cronEveryMinute: "Cada minuto", cronEveryMinutes: "Cada {n} minutos",
      cronHourly: "Cada hora en el minuto {n}", cronEveryHours: "Cada {n} horas", cronDaily: "Todos los días a las {time}",
      cronWeekdays: "De lunes a viernes a las {time}", cronWeekends: "Sábados y domingos a las {time}", cronWeekly: "Cada {day} a las {time}",
      cronMonthly: "El día {n} de cada mes a las {time}",
      cronNext: "próxima {when}", cronLast: "última {when}", cronRuns: "ejecuciones: {n}", cronOff: "desactivada", cronLastError: "Última ejecución: {error}",
      save: "Guardar", voiceDictate: "Dictar", voiceMenu: "Dictado por voz…", voiceTitle: "Dictado por voz", voiceDone: "Listo",
      voiceHelp: "Lo que dices se envía a OpenRouter, se convierte en texto y se escribe en la sesión abierta. No se pulsa Enter por ti.",
      voiceHelpLocal: "Lo que dices se convierte en texto en el Mac, sin salir de él, y se escribe en la sesión abierta. No se pulsa Enter por ti. Gratis y rápido, pero falla con palabras técnicas en otro idioma.",
      voiceEngine: "Transcribir con", voiceLocalName: "TinyASR (en el Mac)", voiceNoKeyYet: "sin clave", voiceToDownload: "descargar 34 MB",
      voiceDownload: "Descargar modelo (34 MB)", voiceDownloading: "Descargando el modelo… {p} %", voiceReady: "Modelo descargado.",
      voiceDownloadFailed: "No se ha podido descargar el modelo", voiceNeedsModel: "Descarga primero el modelo de TinyASR.",
      voiceKey: "Clave de OpenRouter", voiceKeySaved: "Guardada. Escribe otra para cambiarla", voiceForget: "Quitar la clave guardada",
      confirmVoiceForget: "¿Quitar la clave de OpenRouter guardada en el Mac?",
      voicePlain: "La clave se guarda en el Mac. Esta página no va cifrada (HTTP): guárdala desde el propio Mac o en una red de confianza.",
      voiceModel: "Modelo", voiceLanguage: "Idioma", voiceAuto: "Detectarlo",
      voiceInsecure: "Los navegadores solo permiten el micrófono en páginas HTTPS o en el mismo ordenador. Abre {url} en el Mac, o pon esta página detrás de HTTPS. En el móvil, mientras tanto: Pegar, y el micrófono del teclado.",
      voiceNoRecorder: "Este navegador no puede grabar audio.",
      voiceTest: "Probar voz", voiceTestStop: "Parar y transcribir", voiceTestTook: "{took} s en transcribir",
      voiceCost: "coste {cost} $", voiceListening: "Escuchando…", voiceWorking: "Transcribiendo…",
      voiceDenied: "El navegador no tiene permiso para usar el micrófono.", voiceNoMic: "No se ha encontrado ningún micrófono.",
      voiceNothing: "No se ha oído nada.", voiceFailed: "No se ha podido transcribir", voiceNeedsKey: "Añade primero tu clave de OpenRouter.",
      voiceLost: "Se ha perdido la conexión mientras se transcribía.",
      confirmSandboxRemove: "¿Eliminar el sandbox «{name}»? Se pierde todo lo que haya dentro y no esté en la carpeta del proyecto.",
    },
  };
  const lang = (navigator.languages || [navigator.language]).some((l) => /^(es|ca|gl|eu)\b/i.test(l)) ? "es" : "en";
  const t = (key, vars) => {
    let s = strings[lang][key] ?? strings.en[key] ?? key;
    for (const k in vars || {}) s = s.replace(`{${k}}`, vars[k]);
    return s;
  };
  document.documentElement.lang = lang;
  function translate(root) {
    for (const el of root.querySelectorAll("[data-i18n]")) el.textContent = t(el.dataset.i18n);
    for (const el of root.querySelectorAll("[data-i18n-placeholder]")) el.placeholder = t(el.dataset.i18nPlaceholder);
    for (const el of root.querySelectorAll("[data-i18n-label]")) el.setAttribute("aria-label", t(el.dataset.i18nLabel));
    for (const el of root.querySelectorAll("[data-i18n-title]")) el.title = t(el.dataset.i18nTitle);
  }
  translate(document);

  // MARK: Storage (a private window may refuse it; the page still works for this visit)

  const browserStore = {
    get(k) { try { return localStorage.getItem(k); } catch { return null; } },
    set(k, v) { try { v == null ? localStorage.removeItem(k) : localStorage.setItem(k, v); } catch {} },
  };

  // The machines this page can show: the one that serves it ("home") and those added by hand.
  // [{ origin, name, named }]; without a name of its own, each goes by what it calls itself.
  const home = location.origin;
  let machines = (() => {
    try { return JSON.parse(browserStore.get("machines") || "[]").filter((m) => m.origin && m.origin !== home); } catch { return []; }
  })();
  let machine = browserStore.get("machine") || home;
  if (!machines.some((m) => m.origin === machine)) machine = home;

  // What is kept in the browser belongs to one machine. Home has the plain keys, as before there were several.
  const machineKey = (origin, k) => (origin === home ? k : `${origin}|${k}`);
  const store = {
    get: (k) => browserStore.get(machineKey(machine, k)),
    set: (k, v) => browserStore.set(machineKey(machine, k), v),
  };
  const storedList = (k) => { try { return JSON.parse(store.get(k) || "[]"); } catch { return []; } };

  // Tokens can arrive in the link (#token=…) so the Mac can show one URL to open; never keep it in the
  // address bar. The link is the one of the machine that serves the page.
  const hashToken = new URLSearchParams(location.hash.slice(1)).get("token");
  if (hashToken) {
    machine = home;
    browserStore.set("machine", null);
    store.set("token", hashToken);
    history.replaceState(null, "", location.pathname);
  }

  // MARK: Frames

  function frame(kind, payload) {
    const out = new Uint8Array(5 + payload.length);
    new DataView(out.buffer).setUint32(0, payload.length + 1);
    out[4] = kind;
    out.set(payload, 5);
    return out;
  }
  const jsonFrame = (msg) => frame(KIND_JSON, encoder.encode(JSON.stringify(msg)));
  function uuidBytes(id) {
    const hex = id.replace(/-/g, "");
    const b = new Uint8Array(16);
    for (let i = 0; i < 16; i++) b[i] = parseInt(hex.substr(i * 2, 2), 16);
    return b;
  }
  function bytesUUID(b) {
    const h = Array.from(b, (x) => x.toString(16).padStart(2, "0")).join("").toUpperCase();
    return `${h.slice(0, 8)}-${h.slice(8, 12)}-${h.slice(12, 16)}-${h.slice(16, 20)}-${h.slice(20)}`;
  }
  function inputFrame(id, bytes) {
    const p = new Uint8Array(16 + bytes.length);
    p.set(uuidBytes(id));
    p.set(bytes, 16);
    return frame(KIND_INPUT, p);
  }

  // MARK: State

  const live = new Map();     // id → SessionInfo from the daemon (running, or exited but not removed)
  let catalog = { workspaces: [], projects: [], presets: [], sessions: [] }; // from the app's state file
  let current = null;         // the last one open comes back once the machine has answered
  let loaded = false;         // the machine has answered since it was chosen
  let unreachable = false;
  let workspace = store.get("workspace") || "";
  let ws = null;
  // What opens the machine: the key this browser got when it signed in, or the password until it gets one.
  let device = null;
  let token = null;
  let nextReq = 1;
  const pending = new Map();
  let retryDelay = 1000;
  let retryTimer = null;
  let catalogTimer = null;
  // Project groups folded on this browser (project id, or "cwd:<folder>" for folders without a project).
  // The order of the projects in this browser (dragged by their name), like `collapsed`.
  let projectOrder = storedList("projectOrder");
  const byProjectOrder = (keys) => {
    const at = (k) => { const i = projectOrder.indexOf(k); return i < 0 ? Infinity : i; };
    return keys.map((k, i) => [k, i]).sort((a, b) => (at(a[0]) - at(b[0])) || (a[1] - b[1])).map((p) => p[0]);
  };
  // Sessions in no project, in the home folder: the app saves them with this project.
  const noProjectID = "00000000-0000-0000-0000-000000000000";
  const inHome = (v) => v.projectID === noProjectID
    || (!v.projectID && !!catalog.home && v.cwd === catalog.home && !catalog.projects.some((p) => p.path === v.cwd));
  const groupKeyOf = (v) => (inHome(v) ? "home" : v.projectID || `cwd:${v.cwd}`);
  const groupKey = (g) => g.home ? "home" : g.id || `cwd:${g.items[0]?.cwd || g.name}`;
  let allGroupKeys = [];
  let drag = null;          // the project being moved
  let renderPending = false;
  let dragEndedAt = 0;

  const collapsed = new Set(storedList("collapsed"));
  // Restart of a running session: stop it, then start it once the daemon reports the exit.
  const restartAfterExit = new Map(); // id → resume?
  const startedWithParent = new Set();

  token = store.get("token");
  device = token ? null : store.get("device");
  const canSignIn = () => !!(token || device);

  // MARK: Windows: one, two or four on screen, each with a terminal and a session

  const narrow = matchMedia("(max-width: 720px)");
  const maxPanes = 4;
  let layout = [1, 2, 4].find((n) => String(n) === browserStore.get("layout")) || 1;
  const paneCount = () => (narrow.matches ? 1 : layout);
  // The session of each window. Those past the ones on screen are the last ones seen: what comes back
  // when there is room for more. `current` is always the one of the active window.
  let slots = Array(maxPanes).fill(null);
  let active = 0;
  let zoomedFrom = null;      // what was on screen before one window was enlarged

  const panes = Array.from({ length: maxPanes }, (_, index) => makePane(index));
  const activePane = () => panes[active];
  const shownPanes = () => panes.slice(0, paneCount());
  const paneOf = (id) => shownPanes().find((p) => slots[p.index] === id);

  function makePane(index) {
    const root = $("pane-template").content.firstElementChild.cloneNode(true);
    translate(root);
    const parts = {};
    for (const e of root.querySelectorAll("[data-part]")) parts[e.dataset.part] = e;
    const term = new Terminal({
      fontFamily: 'ui-monospace, "SF Mono", SFMono-Regular, Menlo, Consolas, monospace',
      fontSize: 13,
      cursorBlink: true,
      scrollback: 10000,
      theme: {
        background: "#0F1013", foreground: "#D4D4DC", cursor: "#ECECF1", cursorAccent: "#0F1013",
        selectionBackground: "rgba(76, 141, 255, 0.35)",
        black: "#1A1B20", red: "#FF6B6B", green: "#3DD68C", yellow: "#FFB020",
        blue: "#4C8DFF", magenta: "#C792EA", cyan: "#5CCFE6", white: "#D4D4DC",
        brightBlack: "#5C5E66", brightRed: "#FF8787", brightGreen: "#6BE3A8", brightYellow: "#FFC85C",
        brightBlue: "#7AABFF", brightMagenta: "#DDB3FF", brightCyan: "#8BE0F0", brightWhite: "#ECECF1",
      },
    });
    const fit = new FitAddon.FitAddon();
    term.loadAddon(fit);
    // `attached`: the session whose output it gets, once `ready`. `foreign`: that session has the size of another screen.
    const pane = { index, root, parts, term, fit, attached: null, attach: 0, ready: false, opened: false, foreign: false, adopting: false, fitTimer: null };
    root.hidden = index > 0;
    $("panes").append(root);

    // Using a window, by mouse or keyboard, makes it the active one. In the capture phase: before its buttons act.
    root.addEventListener("pointerdown", () => activate(index), true);
    root.addEventListener("focusin", () => activate(index));

    term.onData((d) => { reclaimSize(pane); sendInput(encoder.encode(d), pane); });
    term.onBinary((d) => sendInput(Uint8Array.from(d, (c) => c.charCodeAt(0) & 0xff), pane));
    term.onResize(({ cols, rows }) => {
      if (pane.attached && !pane.adopting) send({ type: "resize", id: pane.attached, cols, rows });
    });
    new ResizeObserver(() => refit(pane)).observe(parts.card);

    // xterm drops touches while the program tracks the mouse, and has no history to scroll on the
    // alternate screen: full-screen agents do both, so a finger could not scroll their conversation.
    // There a drag becomes wheel events, which xterm reports to the program.
    let touchY = null;
    const touchScrolls = () => !pane.foreign
      && (term.modes.mouseTrackingMode !== "none" || term.buffer.active.type === "alternate");
    parts.terminal.addEventListener("touchstart", (e) => {
      touchY = e.touches.length === 1 && touchScrolls() ? e.touches[0].clientY : null;
    }, { passive: true });
    parts.terminal.addEventListener("touchmove", (e) => {
      if (touchY === null || e.touches.length !== 1 || !term.element) return;
      const t = e.touches[0];
      const deltaY = touchY - t.clientY;
      touchY = t.clientY;
      e.preventDefault();
      if (deltaY) term.element.dispatchEvent(new WheelEvent("wheel", {
        deltaY, deltaMode: 0, clientX: t.clientX, clientY: t.clientY, bubbles: true, cancelable: true,
      }));
    }, { passive: false });
    parts.terminal.addEventListener("touchend", () => { touchY = null; }, { passive: true });
    parts.terminal.addEventListener("touchcancel", () => { touchY = null; }, { passive: true });

    parts["fit-here"].onclick = () => { reclaimSize(pane); focusTerminal(); };
    parts.back.onclick = () => select(null);
    // Focusing the terminal pops the on-screen keyboard over the agent's last lines on phones.
    parts.allow.onclick = () => { sendInput(encoder.encode("\r"), pane); focusTerminal(); };
    parts.deny.onclick = () => { sendInput(encoder.encode("\x1b"), pane); focusTerminal(); };
    parts.resume.onclick = () => slots[index] && start(slots[index], true);
    parts.restart.onclick = () => slots[index] && start(slots[index], false);
    parts.pause.onclick = () => slots[index] && togglePause(slots[index]);
    parts.voice.onclick = () => dictate();
    parts.zoom.onclick = () => toggleZoom();
    return pane;
  }

  // A session has one size, shared with the Mac app and other browsers. When another screen sets
  // it, this one follows (drawing output laid out for another size garbles it) until it is used again.
  function setForeign(pane, on) {
    pane.foreign = on;
    pane.parts.card.classList.toggle("foreign", on);
    pane.parts.resized.hidden = !on;
  }

  function adoptSize(pane, cols, rows) {
    const { term, fit, parts } = pane;
    if (!pane.opened || !cols || !rows) return;
    const own = fit.proposeDimensions();
    if (own && own.cols === cols && own.rows === rows) {
      if (pane.foreign) setForeign(pane, false);
    } else if (!pane.foreign) {
      setForeign(pane, true);
    }
    if (cols === term.cols && rows === term.rows) return;
    pane.adopting = true;
    term.resize(cols, rows);
    pane.adopting = false;
    // What matters is at the end: agents keep their prompt on the last lines.
    requestAnimationFrame(() => { parts.card.scrollTop = parts.card.scrollHeight; });
  }

  function reclaimSize(pane) {
    if (!pane.foreign) return;
    setForeign(pane, false);
    pane.fit.fit();  // differs from the adopted size, so onResize tells the daemon
  }
  const reclaimSizes = () => shownPanes().forEach(reclaimSize);

  function refit(pane) {
    clearTimeout(pane.fitTimer);
    pane.fitTimer = setTimeout(() => {
      if (pane.opened && !pane.foreign && !pane.root.hidden && !pane.parts.card.hidden) pane.fit.fit();
    }, 60);
  }

  // On phones the on-screen keyboard would cover the agent's last lines, where its prompt is.
  const focusTerminal = () => { if (!matchMedia("(pointer: coarse)").matches) activePane().term.focus(); };

  function setCurrent(id) {
    current = id;
    store.set("session", id);
  }

  function activate(index) {
    if (index === active || index >= paneCount()) return;
    active = index;
    setCurrent(slots[index]);
    zoomedFrom = null;
    render();
  }

  /// Puts a session in a window. If it is in another one on screen they swap; otherwise the one that
  /// leaves becomes the last seen.
  function place(index, id) {
    const old = slots[index], at = slots.indexOf(id), n = paneCount();
    if (at === index) return;
    slots[index] = id;
    if (at >= 0 && at < n) { slots[at] = old; return; }
    if (at >= 0) slots.splice(at, 1);
    if (old) slots.splice(n, 0, old);
    while (slots.length < maxPanes) slots.push(null);
    slots.length = maxPanes;
  }

  /// Windows with nothing to show get sessions that are running and not on screen.
  function fillSlots(from) {
    const n = paneCount();
    for (let i = from; i < n; i++) {
      if (slots[i] && (from ? isRunning(slots[i]) : known(slots[i]))) continue;
      const next = openSessions().find((v) => !slots.slice(0, n).includes(v.id));
      const hidden = next ? slots.indexOf(next.id) : -1;
      if (hidden >= 0) slots[hidden] = null;
      slots[i] = next ? next.id : null;
    }
  }

  function setLayout(n) {
    zoomedFrom = null;
    const before = paneCount();
    layout = n;
    browserStore.set("layout", n === 1 ? null : String(n));
    layoutChanged(before);
    focusTerminal();
  }

  function layoutChanged(before) {
    const n = paneCount();
    if (active >= n) {
      [slots[0], slots[active]] = [slots[active], slots[0]];
      active = 0;
    }
    if (n > before && loaded) fillSlots(before);
    setCurrent(slots[active]);
    syncPanes();
    render();
  }

  /// Leaves the active window alone on screen, or brings back the others.
  function toggleZoom() {
    const before = paneCount();
    if (before > 1) {
      const from = { layout, slots: [...slots], active };
      const [id] = slots.splice(active, 1);
      slots.unshift(id);
      active = 0;
      setLayout(1);
      zoomedFrom = from;
    } else if (zoomedFrom) {
      ({ slots, active } = zoomedFrom);
      setLayout(zoomedFrom.layout);
    }
    render();
  }

  let wasNarrow = narrow.matches;
  narrow.addEventListener("change", () => {
    const before = wasNarrow ? 1 : layout;
    wasNarrow = narrow.matches;
    zoomedFrom = null;
    layoutChanged(before);
    $("app").dataset.view = current ? "terminal" : "list";
  });

  /// Every window shows its session: those that change let go of theirs first, as one session may move
  /// from a window to another. `again` is one to attach from scratch (it is a new process, or is gone).
  function syncPanes(again) {
    const n = paneCount();
    $("panes").dataset.layout = n;
    for (const pane of panes) {
      pane.root.hidden = pane.index >= n;
      const id = pane.index < n ? slots[pane.index] : null;
      if (pane.attached && (pane.attached !== id || id === again)) {
        send({ type: "detach", id: pane.attached });
        pane.attached = null;
      }
      const size = narrow.matches || n === 4 ? 12 : 13;
      if (pane.term.options.fontSize !== size) { pane.term.options.fontSize = size; refit(pane); }
    }
    for (const pane of shownPanes()) if (slots[pane.index] && !pane.attached) open(pane);
    if (dictatingTo) {
      const pane = paneOf(dictatingTo);
      if (pane) pane.parts.stopped.before($("voice-bar"));
      else if (recording) cancelDictation();
    }
    if (loaded) store.set("windows", slots.some(Boolean) ? JSON.stringify(slots) : null);
  }

  /// What was on screen when this browser was last here.
  function restoreSlots() {
    const kept = storedList("windows");
    slots = Array.from({ length: maxPanes }, (_, i) => kept[i] || null);
    active = 0;
    const id = store.get("session");
    if (!id) { if (paneCount() === 1) { slots.unshift(null); slots.length = maxPanes; } return; }
    const at = slots.indexOf(id);
    if (at >= 0 && at < paneCount()) active = at; else place(0, id);
  }

  // MARK: List width (of this browser, the same for every machine)

  const sidebarDefault = 260, sidebarMin = 200;
  // The open sessions on the right, folded to their initials or not; folded from the start where there is little room.
  let windowsFolded = (browserStore.get("windowsFolded") ?? String(innerWidth < 1000)) === "true";
  const windowsWidth = () => (windowsFolded ? 57 : 210);
  // The terminal keeps at least 360 px; a narrower window shrinks the list but not the width kept.
  const sidebarMax = () => Math.max(sidebarMin, Math.min(600, innerWidth - windowsWidth() - 360));
  let sidebarWidth = Number(browserStore.get("sidebarWidth")) || sidebarDefault;
  let sidebarFolded = browserStore.get("sidebarFolded") === "true";
  const shownSidebarWidth = () => Math.round(Math.min(sidebarMax(), Math.max(sidebarMin, sidebarWidth)));
  const resizer = $("sidebar-resizer");
  function applySidebarWidth() {
    const width = shownSidebarWidth();
    $("app").style.setProperty("--sidebar-width", `${sidebarFolded ? 57 : width}px`);
    $("app").style.setProperty("--windows-width", `${windowsWidth()}px`);
    resizer.setAttribute("aria-valuemin", sidebarMin);
    resizer.setAttribute("aria-valuemax", sidebarMax());
    resizer.setAttribute("aria-valuenow", width);
  }
  function foldSidebar(folded) {
    sidebarFolded = folded;
    browserStore.set("sidebarFolded", folded ? "true" : null);
    $("sidebar").classList.toggle("folded", folded);
    const label = t(folded ? "unfoldSidebar" : "foldSidebar");
    $("sidebar-fold").title = label;
    $("sidebar-fold").setAttribute("aria-label", label);
    applySidebarWidth();
  }
  $("sidebar-fold").onclick = () => foldSidebar(!sidebarFolded);
  foldSidebar(sidebarFolded);

  function setSidebarWidth(width) {
    sidebarWidth = width;
    applySidebarWidth();
    sidebarWidth = shownSidebarWidth();
  }
  const keepSidebarWidth = () => browserStore.set("sidebarWidth", sidebarWidth === sidebarDefault ? null : String(sidebarWidth));
  let resizing = null;
  resizer.addEventListener("pointerdown", (e) => {
    if (e.button !== 0) return;
    e.preventDefault();  // keeps the focus in the terminal
    resizing = { x: e.clientX, width: shownSidebarWidth(), moved: false };
    resizer.setPointerCapture(e.pointerId);
    resizer.classList.add("dragging");
    document.body.classList.add("resizing");
  });
  resizer.addEventListener("pointermove", (e) => {
    if (!resizing || (!resizing.moved && e.clientX === resizing.x)) return;
    resizing.moved = true;
    setSidebarWidth(resizing.width + e.clientX - resizing.x);
  });
  resizer.addEventListener("lostpointercapture", () => {
    if (resizing?.moved) keepSidebarWidth();
    resizing = null;
    resizer.classList.remove("dragging");
    document.body.classList.remove("resizing");
  });
  resizer.addEventListener("dblclick", () => { setSidebarWidth(sidebarDefault); keepSidebarWidth(); });
  resizer.addEventListener("keydown", (e) => {
    const step = { ArrowLeft: -16, ArrowRight: 16 }[e.key];
    if (!step) return;
    e.preventDefault();
    setSidebarWidth(shownSidebarWidth() + step);
    keepSidebarWidth();
  });
  addEventListener("resize", applySidebarWidth);
  applySidebarWidth();

  // Coming back to this page is using it, as activating the Mac app is.
  addEventListener("focus", reclaimSizes);
  document.addEventListener("visibilitychange", () => { if (!document.hidden && document.hasFocus()) reclaimSizes(); });

  // iOS keeps the page height when the keyboard opens and covers the last lines, where agents
  // put their prompt. Other browsers shrink the page themselves (interactive-widget).
  if (window.visualViewport) {
    visualViewport.addEventListener("resize", () => {
      const covered = visualViewport.height < innerHeight - 1;
      $("app").style.height = covered ? `${visualViewport.height}px` : "";
      if (covered) scrollTo(0, 0);
    });
  }

  // Size for a session that is about to start: that of the window it is in, or will open in.
  function gridSize(id) {
    const { opened, term, fit } = (id && paneOf(id)) || activePane();
    if (opened) return { cols: term.cols, rows: term.rows };
    const dims = fit.proposeDimensions();
    return dims && dims.cols ? dims : { cols: 120, rows: 32 };
  }

  // MARK: Connection

  const isOpen = () => ws && ws.readyState === WebSocket.OPEN;

  function send(msg, reply) {
    if (!isOpen()) return;
    const m = { ...msg, reqID: nextReq++ };
    if (reply) pending.set(m.reqID, reply);
    ws.send(jsonFrame(m));
  }

  function command(msg) {
    if (isOpen()) ws.send(JSON.stringify(msg));
  }

  function sendInput(bytes, { attached } = activePane()) {
    if (attached && isOpen() && live.get(attached)?.running) ws.send(inputFrame(attached, bytes));
  }

  function connect() {
    clearTimeout(retryTimer);
    setConn("connecting");
    ws = new WebSocket(`${machine.replace(/^http/, "ws")}/ws`);
    ws.binaryType = "arraybuffer";
    ws.onopen = () => ws.send(JSON.stringify(token
      ? { type: "auth", token, wantDevice: true, name: browserName() } : { type: "auth", device }));
    ws.onmessage = (ev) => (typeof ev.data === "string" ? onText(JSON.parse(ev.data)) : onFrame(new Uint8Array(ev.data)));
    ws.onclose = (ev) => {
      ws = null;
      for (const pane of panes) pane.attached = null;
      pending.clear();
      voiceDisconnected();
      const asked = passkeyAsked;
      passkeyAsked = null;
      if (ev.code >= 4001 && ev.code <= 4003 || asked) {
        const why = ev.code === 4003 ? (ev.reason === "damaged" ? t("passkeyDamaged") : t("passkeyElsewhere", { hosts: ev.reason }))
          : asked?.answered ? t("passkeyFailed") : asked ? t("passkeyTimeout") : t(token ? "badToken" : "signedOut");
        forgetSignIn();
        showLogin(why);
        return;
      }
      setConn("closed");
      if (!loaded) {
        // Not a blank page: the way to another machine is in the list.
        unreachable = true;
        showApp();
        render();
      }
      retryTimer = setTimeout(connect, retryDelay);
      retryDelay = Math.min(retryDelay * 2, 10000);
    };
  }

  // The app writes new names and sessions to its state file a moment after they change.
  function refreshCatalogSoon() {
    clearTimeout(catalogTimer);
    catalogTimer = setTimeout(() => command({ type: "catalog" }), 800);
  }

  function onText(msg) {
    switch (msg.type) {
      case "passkey":
        passkeyAsked = msg;
        showLogin();
        // Right after the password most browsers let the page ask; if not, there is the button.
        answerPasskey(true);
        break;
      case "security":
        renderSecurity(msg);
        break;
      case "passkeyOptions":
        createPasskey(msg);
        break;
      case "ready":
        retryDelay = 1000;
        passkeyAsked = null;
        if (msg.device) {
          device = msg.device;
          token = null;
          store.set("device", device);
          store.set("token", null);
        } else if (token) {
          store.set("token", token);  // a machine with an older version
        }
        catalog = msg.catalog || catalog;
        if (!loaded) {
          loaded = true;
          unreachable = false;
          restoreSlots();
        }
        nameMachine();
        showApp();
        setConn("open");
        send({ type: "list" }, (r) => {
          live.clear();
          for (const s of r.sessions || []) live.set(s.id, s);
          slots = slots.map((id) => (id && known(id) ? id : null));
          if (paneCount() > 1) fillSlots(0);
          setCurrent(slots[active]);
          $("app").dataset.view = current ? "terminal" : "list";
          render();
          syncPanes();
        });
        pollStats();
        loadCrons();
        loadIdeas();
        break;
      case "catalog":
        catalog = msg.catalog || catalog;
        render();
        break;
      case "dirs":
        // Late replies for an older text would replace the suggestions for what is typed now.
        if (msg.path === $("project-path").value) {
          $("project-dirs").replaceChildren(...msg.dirs.map((d) => Object.assign(document.createElement("option"), { value: d })));
        }
        break;
      case "projectAdded":
        if (msg.missing) {
          if (confirm(t("confirmCreateFolder") + "\n" + msg.path)) addProject(true);
        } else if (msg.error) {
          $("project-error").textContent = msg.error;
          $("project-error").hidden = false;
        } else {
          $("project-dialog").close();
        }
        break;
      case "workspaceAdded":
        if (msg.error) {
          $("workspace-error").textContent = msg.error;
          $("workspace-error").hidden = false;
        } else {
          $("workspace-dialog").close();
          showWorkspace(msg.id);
        }
        break;
      case "failed":
        showError(msg.error || "?");
        break;
      case "restarting":
        showError(t("restartingHost"));
        break;
      case "restarted":
        if (msg.error) { showError(`${t("restartFailed")}: ${msg.error}`); break; }
        // Every session is a new process: connect again from scratch.
        hideError();
        if (ws) ws.close();
        break;
      case "started":
        // Workers brought back by their parent start in the background: no error toast, no selection.
        if (startedWithParent.delete(msg.id)) {
          refreshCatalogSoon();
          break;
        }
        if (msg.error || !msg.id) {
          showError(`${t("startFailed")}: ${msg.error || "?"}`);
          break;
        }
        refreshCatalogSoon();
        select(msg.id, true);
        break;
      case "mcp":
        onMCP(msg);
        break;
      case "sandboxes":
        onSandboxes(msg);
        break;
      case "voice":
        onVoice(msg);
        break;
      case "transcript":
        onTranscript(msg);
        break;
    }
  }

  function onFrame(b) {
    const kind = b[4];
    const payload = b.subarray(5);
    if (kind === KIND_OUTPUT) {
      const id = bytesUUID(payload.subarray(0, 16));
      panes.find((p) => p.ready && p.attached === id)?.term.write(payload.slice(16));
      return;
    }
    if (kind !== KIND_JSON) return;
    const msg = JSON.parse(decoder.decode(payload));
    if (msg.reqID != null && pending.has(msg.reqID)) {
      const cb = pending.get(msg.reqID);
      pending.delete(msg.reqID);
      cb(msg);
      return;
    }
    switch (msg.type) {
      case "sessions":
        for (const s of msg.sessions || []) live.set(s.id, s);
        refreshCatalogSoon();
        break;
      case "status": {
        const s = live.get(msg.id);
        if (!s) break;
        s.status = msg.status;
        s.detail = msg.detail;
        s.permission = msg.permission || false;
        if (msg.exitCode != null) s.exitCode = msg.exitCode;
        if (msg.status === "exited") {
          s.running = false;
          refreshCatalogSoon();
          if (restartAfterExit.has(msg.id)) {
            const resume = restartAfterExit.get(msg.id);
            restartAfterExit.delete(msg.id);
            start(msg.id, resume);
          }
        }
        break;
      }
      case "resized": {
        const pane = panes.find((p) => p.attached === msg.id);
        if (pane) adoptSize(pane, msg.cols, msg.rows);
        return;
      }
      case "crons":
        crons = msg.crons || [];
        refreshCrons();
        break;
      case "ideas":
        ideas = msg.ideas || [];
        refreshIdeas();
        break;
      case "removed":
        live.delete(msg.id);
        refreshCatalogSoon();
        if (paneOf(msg.id)) syncPanes(msg.id);
        break;
    }
    render();
  }

  // MARK: Model

  const saved = (id) => catalog.sessions.find((s) => s.id === id);
  const known = (id) => live.has(id) || !!saved(id);
  const isRunning = (id) => !!live.get(id)?.running;

  /// One row: the daemon's live state, the app's name and project.
  function view(id) {
    const info = live.get(id);
    const meta = saved(id);
    const running = !!info?.running;
    let title = meta?.title || info?.title;
    if (!title) title = info?.command ? info.command.split(/\s+/)[0] : t("shell");
    return {
      id, title, running,
      status: running ? info.status : "stopped",
      permission: running && !!info.permission,
      // What a working agent is doing ("Bash: npm test"), from its tool hooks.
      activity: running && info.status === "working" ? info.detail || null : null,
      projectID: meta?.projectID || null,
      // The session that started this one; the daemon knows before the app has saved it.
      parentID: meta?.parentID || info?.parent || null,
      cwd: info?.cwd || "",
      resumable: !!meta?.resumable,
      pinned: !!meta?.pinned,
      // The Docker sandbox it runs in: starting it again goes back into that one. The daemon knows
      // before the app has saved it.
      sandbox: meta?.sandbox || info?.sandbox || null,
      createdAt: meta?.createdAt ?? info?.createdAt ?? 0,
    };
  }

  function projectName(v) {
    const p = catalog.projects.find((p) => p.id === v.projectID);
    if (p) return p.name;
    if (inHome(v)) return "~";
    return v.cwd.split("/").filter(Boolean).pop() || "/";
  }

  // MARK: Sessions

  /// Brings a session to the active window, or goes to the window that has it. `fromStart`: it is a new process.
  function select(id, fromStart) {
    const pane = id && paneOf(id);
    if (pane) active = pane.index;
    else if (id) place(active, id);
    else slots[active] = null;
    setCurrent(id);
    closeMenu();
    hideError();
    $("app").dataset.view = id ? "terminal" : "list";
    syncPanes(fromStart ? id : undefined);
    render();
    if (id && activePane().attached) focusTerminal();
  }

  /// Shows the session of a window: live ones attach; stopped ones show their last output if the Mac still has it.
  function open(pane) {
    const { term, fit, parts } = pane;
    const id = slots[pane.index];
    if (!live.has(id)) {
      parts.card.hidden = true;
      parts.empty.hidden = false;
      return;
    }
    pane.attached = id;
    parts.card.hidden = false;
    parts.empty.hidden = true;
    if (!pane.opened) {
      term.open(parts.terminal);
      pane.opened = true;
    }
    term.reset();
    setForeign(pane, false);
    fit.fit();
    // The replay follows the reply. What comes before is that of an earlier attach, left and taken up again
    // in a moment (one, two, one window): written too, it would show the history twice.
    const attach = ++pane.attach;
    pane.ready = false;
    send({ type: "attach", id }, (r) => {
      if (r.error || pane.attached !== id || pane.attach !== attach) return;
      pane.ready = true;
      if (!isRunning(id)) return;
      // Same nudge as the app: full-screen programs repaint after the replay.
      send({ type: "resize", id, cols: Math.max(term.cols - 1, 2), rows: term.rows });
      setTimeout(() => pane.attached === id && send({ type: "resize", id, cols: term.cols, rows: term.rows }), 150);
      if (pane === activePane()) focusTerminal();
    });
  }

  /// The sessions started by this one, in its project: they stop and start with it, like in the app.
  function workerIDs(id) {
    const projectID = view(id).projectID;
    const ids = new Set([...live.keys(), ...catalog.sessions.map((s) => s.id)]);
    return [...ids].filter((w) => {
      const v = view(w);
      return w !== id && v.parentID === id && v.projectID === projectID;
    });
  }

  function start(id, resume) {
    command({ type: "start", id, resume, ...gridSize(id) });
    // A worker with no saved conversation stays stopped: its command alone would not repeat its brief.
    for (const w of workerIDs(id)) {
      if (isRunning(w) || !view(w).resumable) continue;
      startedWithParent.add(w);
      command({ type: "start", id: w, resume: true, ...gridSize(w) });
    }
  }

  function newSession(projectID, presetID) {
    closeMenu();
    command({ type: "new", projectID, presetID, ...gridSize() });
  }

  function newHomeShell() {
    closeMenu();
    command({ type: "new", home: true, ...gridSize() });
  }

  /// Ends the process but keeps the session, like "Stop" in the app: it can be started or resumed later.
  function stop(id) {
    for (const sid of [id, ...workerIDs(id)]) {
      restartAfterExit.delete(sid);
      if (isRunning(sid)) send({ type: "kill", id: sid });
    }
  }

  /// For a row of icon buttons, where a slip would end an agent in the middle of its work.
  function confirmStop(id) {
    const busy = [id, ...workerIDs(id)].some((sid) => isRunning(sid) && ["working", "needsInput"].includes(view(sid).status));
    if (!busy || confirm(t("confirmStop", { title: view(id).title }))) {
      stop(id);
      setTimeout(pollStats, 300);
    }
  }

  function restart(id, resume) {
    if (!isRunning(id)) return start(id, resume);
    restartAfterExit.set(id, resume);
    send({ type: "kill", id });
  }

  function togglePause(id) {
    const s = live.get(id);
    if (s?.running) send({ type: s.status === "paused" ? "continue" : "pause", id }, () => setTimeout(pollStats, 300));
  }

  // MARK: Rendering

  function el(tag, cls, text) {
    const e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text != null) e.textContent = text;
    return e;
  }

  const plusIcon = '<svg viewBox="0 0 16 16" width="14" height="14" aria-hidden="true"><path d="M8 3v10M3 8h10" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"/></svg>';
  const chevronIcon = '<svg class="chevron" viewBox="0 0 16 16" width="10" height="10" aria-hidden="true"><path d="M4 6l4 4 4-4" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></svg>';
  const pinIcon = '<svg viewBox="0 0 16 16" width="12" height="12" aria-hidden="true"><path d="M6 2h4l-.6 4.2L12 9H4l2.6-2.8z" fill="currentColor"/><path d="M8 9v5" stroke="currentColor" stroke-width="1.6" stroke-linecap="round"/></svg>';
  const moreIcon = '<svg viewBox="0 0 16 16" width="14" height="14" aria-hidden="true"><circle cx="3.5" cy="8" r="1.4" fill="currentColor"/><circle cx="8" cy="8" r="1.4" fill="currentColor"/><circle cx="12.5" cy="8" r="1.4" fill="currentColor"/></svg>';
  const pauseIcon = '<svg viewBox="0 0 16 16" width="12" height="12" aria-hidden="true"><rect x="4" y="3" width="2.6" height="10" rx="0.8" fill="currentColor"/><rect x="9.4" y="3" width="2.6" height="10" rx="0.8" fill="currentColor"/></svg>';
  const stopIcon = '<svg viewBox="0 0 16 16" width="12" height="12" aria-hidden="true"><rect x="3.5" y="3.5" width="9" height="9" rx="1.6" fill="currentColor"/></svg>';
  const playIcon = '<svg viewBox="0 0 16 16" width="12" height="12" aria-hidden="true"><path d="M5 3.2v9.6a.6.6 0 0 0 .9.5l7.4-4.8a.6.6 0 0 0 0-1L5.9 2.7a.6.6 0 0 0-.9.5z" fill="currentColor"/></svg>';

  // MARK: Workspaces

  // `FolderColor` in the app (UI/Theme.swift).
  const spaceColors = {
    blue: [59, 130, 246], purple: [139, 92, 246], pink: [236, 72, 153], red: [239, 68, 68],
    orange: [249, 115, 22], yellow: [234, 179, 8], green: [34, 197, 94], gray: [142, 142, 147],
  };
  // The app names its icons as SF Symbols, which may not be served on a web page: these are drawn for it.
  // Same names and order as `Workspace.symbols`.
  const stroke = (d) => `<path d="${d}" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/>`;
  const solid = (d) => `<path d="${d}" fill="currentColor" fill-rule="evenodd"/>`;
  const spaceSymbols = {
    "square.stack.3d.up.fill": solid("M8 1.8 14.2 5 8 8.2 1.8 5z") + stroke("M2.2 8.2 8 11.2l5.8-3M2.2 11.2 8 14.2l5.8-3"),
    "briefcase.fill": solid("M2.8 5h10.4c.7 0 1.3.6 1.3 1.3v5.9c0 .7-.6 1.3-1.3 1.3H2.8c-.7 0-1.3-.6-1.3-1.3V6.300c0-.7.6-1.300 1.300-1.300z") + stroke("M5.800 4.600V3.200c0-.4.3-.7.7-.7h3c.4 0 .7.3.7.7v1.400"),
    "house.fill": solid("M8 1.800 14.600 7.600h-1.700v5.200c0 .6-.4 1-1 1H9.600V10H6.400v3.800H4.100c-.6 0-1-.4-1-1V7.600H1.400z"),
    "hammer.fill": solid("M4.200 2.200h5.600c1.700 0 3 1 3.700 2.800l-2.300-.6v1.800H4.200z") + solid("M6.400 7h2.600v6.400c0 .4-.3.8-.8.8h-1c-.5 0-.8-.4-.8-.8z"),
    "flask.fill": solid("M5.400 1.600h5.200v1.500h-.7v3.300l3.500 6c.5 1-.1 2-1.200 2H3.800c-1.100 0-1.700-1-1.200-2l3.500-6V3.100h-.7z"),
    "graduationcap.fill": solid("M8 2.600 15.400 6 8 9.400.6 6z") + solid("M3.800 8.700 8 10.700l4.200-2v2.700c-1 1.100-2.500 1.700-4.200 1.700s-3.200-.6-4.200-1.700z") + stroke("M14.400 6.600v4"),
    "gamecontroller.fill": solid("M4.600 4h6.800c2.200 0 3.600 2.800 3.600 6.200 0 1.900-1.900 2.500-3.100 1.200L10.700 10H5.300l-1.200 1.400C2.900 12.700 1 12.100 1 10.200 1 6.800 2.400 4 4.600 4zm.1 1.700v1H3.700v1.200h1v1h1.200v-1h1V6.700h-1v-1zm6.200.9a.9.9 0 1 0 0 1.800.9.9 0 0 0 0-1.800z"),
    "paintbrush.fill": solid("M13.900 1.800c.6.600.4 1.400-.1 2L8.700 9.700 6.400 7.400l5.700-5.300c.6-.6 1.300-.8 1.800-.3z") + solid("M5.500 8.300 7.800 10.600c.2 2.300-2.200 4-6 3.300 1.300-.8 1.200-1.700 1.400-3 .2-1.400 1.100-2.400 2.300-2.600z"),
    "leaf.fill": solid("M13.900 2c.6 5.800-1 10.600-5.700 10.800-1.100 0-2.100-.3-2.900-.9L3.700 14l-1.200-.9L9 6.500C6.700 7.400 4.900 8.700 3.600 10.300 2.300 5.200 7 3.600 13.900 2z"),
    "bolt.fill": solid("M9.800 1.200 3 9.200h4.200l-1.100 5.600L13 6.700H8.700z"),
    "star.fill": solid("m8 1.400 2 4.300 4.700.6-3.500 3.200.9 4.700L8 11.900l-4.100 2.300.9-4.700L1.300 6.300 6 5.700z"),
    "heart.fill": solid("M8 14 2.600 8.700C.4 6.400 1.600 2.700 4.600 2.700c1.500 0 2.700.8 3.400 2 .7-1.200 1.900-2 3.400-2 3 0 4.200 3.700 2 6z"),
    "globe": stroke("M8 1.900a6.100 6.100 0 1 0 0 12.200A6.100 6.100 0 0 0 8 1.900zM2 8h12M8 1.900c-3.400 3.400-3.400 8.800 0 12.200 3.400-3.400 3.400-8.800 0-12.200z"),
    "server.rack": solid("M3 2h10c.6 0 1 .4 1 1v2.200c0 .6-.4 1-1 1H3c-.6 0-1-.4-1-1V3c0-.6.4-1 1-1zm1.200 1.400v1.400h1.400V3.400zM3 7.300h10c.6 0 1 .4 1 1v4.700c0 .6-.4 1-1 1H3c-.6 0-1-.4-1-1V8.300c0-.6.4-1 1-1zm1.200 1.500v1.400h1.400V8.800zm0 2.500v1.400h1.400v-1.400z"),
    "cpu": solid("M4.500 3.500h7c.6 0 1 .4 1 1v7c0 .6-.4 1-1 1h-7c-.6 0-1-.4-1-1v-7c0-.6.4-1 1-1zM6 6v4h4V6z") + stroke("M6 1.500v1.500M10 1.500v1.500M6 13v1.500M10 13v1.500M1.500 6H3M1.500 10H3M13 6h1.500M13 10h1.500"),
    "book.fill": solid("M7.400 4.100C5.700 3 3.700 2.700 1.400 3v9.600c2.300-.3 4.300 0 6 1.100zM8.600 4.100c1.700-1.100 3.700-1.400 6-1.100v9.600c-2.300-.3-4.300 0-6 1.100z"),
  };
  const spaceIcon = (symbol) =>
    `<svg viewBox="0 0 16 16" width="14" height="14" aria-hidden="true">${spaceSymbols[symbol] || spaceSymbols["square.stack.3d.up.fill"]}</svg>`;
  const allSpacesIcon = `<svg viewBox="0 0 16 16" width="14" height="14" aria-hidden="true">${solid("M3 2h3.200c.6 0 1 .4 1 1v3.200c0 .6-.4 1-1 1H3c-.6 0-1-.4-1-1V3c0-.6.4-1 1-1zM9.800 2H13c.6 0 1 .4 1 1v3.200c0 .6-.4 1-1 1H9.800c-.6 0-1-.4-1-1V3c0-.6.4-1 1-1zM3 8.800h3.200c.6 0 1 .4 1 1V13c0 .6-.4 1-1 1H3c-.6 0-1-.4-1-1V9.800c0-.6.4-1 1-1zM9.800 8.800H13c.6 0 1 .4 1 1V13c0 .6-.4 1-1 1H9.800c-.6 0-1-.4-1-1V9.800c0-.6.4-1 1-1z")}</svg>`;
  const rgbOf = (color) => spaceColors[color] || spaceColors.blue;
  const tinted = (node, color) => { node.style.setProperty("--space", `rgb(${rgbOf(color)})`); return node; };

  /// The workspace on screen: the chosen one or, when there is only one, that one.
  const shownSpace = () => catalog.workspaces.find((w) => w.id === workspace)
    || (catalog.workspaces.length === 1 ? catalog.workspaces[0] : null);

  function showWorkspace(id) {
    workspace = id;
    store.set("workspace", workspace || null);
    render();
    $("sessions").scrollTop = 0;
  }

  /// As in the app: the chosen workspace tints the sidebar (20 % over graphite) and is the accent.
  function paintSpace(space) {
    const root = document.documentElement.style;
    if (!space) { root.removeProperty("--sidebar"); root.removeProperty("--accent"); return; }
    const c = rgbOf(space.color);
    root.setProperty("--sidebar", `rgb(${[18, 18, 22].map((base, i) => Math.round(base + (c[i] - base) * 0.2))})`);
    root.setProperty("--accent", `rgb(${c})`);
  }

  function spaceDot(space, waiting) {
    const on = space ? shownSpace()?.id === space.id : !shownSpace();
    const name = space ? space.name : t("allWorkspaces");
    const b = el("button", "space-dot");
    b.type = "button";
    b.innerHTML = space ? spaceIcon(space.symbol) : allSpacesIcon;
    if (space) tinted(b, space.color);
    b.dataset.space = space ? space.id : "";
    b.setAttribute("aria-pressed", String(on));
    b.title = waiting ? `${name} — ${t("nNeedInput", { n: waiting })}` : name;
    b.setAttribute("aria-label", b.title);
    if (waiting) b.append(el("span", "space-badge", String(waiting)));
    b.onclick = () => {
      if (sidebarFolded) foldSidebar(false);  // to see what is in it
      showWorkspace(space ? space.id : "");
    };
    return b;
  }

  function renderWorkspaces(groups) {
    if (loaded && workspace && !catalog.workspaces.some((w) => w.id === workspace)) workspace = "";
    const space = shownSpace();
    const many = catalog.workspaces.length > 1;
    paintSpace(space);

    const inside = groups.filter((g) => !many || !space || g.spaceID === space.id);
    const projects = inside.filter((g) => g.id).length;
    const running = inside.reduce((n, g) => n + g.items.filter((v) => v.running).length, 0);
    const badge = $("space-badge");
    badge.innerHTML = space ? spaceIcon(space.symbol) : allSpacesIcon;
    if (space) tinted(badge, space.color); else badge.style.removeProperty("--space");
    $("space-name").textContent = space ? space.name : t("allWorkspaces");
    $("space-count").textContent = [projects === 1 ? t("oneProject") : t("nProjects", { n: projects }),
      running && t("nRunning", { n: running })].filter(Boolean).join(" · ");
    $("space-title").hidden = !catalog.workspaces.length;

    $("add-workspace").hidden = !catalog.spaces;
    $("spaces").hidden = !many && !catalog.spaces;
    // Redrawn on every status change: keep the scroll and the keyboard focus.
    const dots = $("space-dots");
    const scroll = dots.scrollLeft;
    const focused = dots.contains(document.activeElement) ? document.activeElement.dataset.space : null;
    const waiting = (id) => groups.filter((g) => g.spaceID === id)
      .reduce((n, g) => n + g.items.filter((v) => v.running && v.status === "needsInput").length, 0);
    dots.replaceChildren(...(many ? [spaceDot(null, 0)] : []), ...catalog.workspaces.map((w) => spaceDot(w, waiting(w.id))));
    dots.scrollLeft = scroll;
    if (focused !== null) [...dots.children].find((d) => d.dataset.space === focused)?.focus({ preventScroll: true });
    // Not while the page is hidden (first catalog): nothing would scroll.
    if (dots.offsetParent && dots.dataset.shown !== String(space?.id)) {
      dots.dataset.shown = String(space?.id);
      dots.querySelector('[aria-pressed="true"]')?.scrollIntoView({ block: "nearest", inline: "nearest" });
    }
  }

  function moveProject(projectID, workspaceID) {
    const p = catalog.projects.find((x) => x.id === projectID);
    if (!p || p.workspaceID === workspaceID) return;
    command({ type: "moveProject", id: projectID, workspaceID });
  }

  let newSpace = { symbol: "", color: "" };

  function drawSpaceForm() {
    const pick = (box, names, key, fill) => {
      $(box).replaceChildren(...names.map((name) => {
        const b = el("button", "space-dot");
        b.type = "button";
        fill(b, name);
        b.setAttribute("aria-pressed", String(newSpace[key] === name));
        b.onclick = () => {
          newSpace[key] = name;
          drawSpaceForm();
          $(box).querySelector('[aria-pressed="true"]').focus();
        };
        return b;
      }));
    };
    pick("workspace-symbols", Object.keys(spaceSymbols), "symbol", (b, name) => {
      b.innerHTML = spaceIcon(name);
      tinted(b, newSpace.color);
      b.setAttribute("aria-label", name.replace(/\.fill$/, "").replaceAll(".", " "));
    });
    pick("workspace-colors", Object.keys(spaceColors), "color", (b, name) => {
      b.classList.add("swatch");
      tinted(b, name);
      b.title = t(name);
      b.setAttribute("aria-label", t(name));
    });
  }

  $("add-workspace").onclick = () => {
    // The next ones in the lists, as the app does.
    const n = catalog.workspaces.length;
    const next = (names) => names[n % names.length];
    newSpace = { symbol: next(Object.keys(spaceSymbols)), color: next(Object.keys(spaceColors)) };
    $("workspace-form").reset();
    $("workspace-error").hidden = true;
    drawSpaceForm();
    $("workspace-dialog").showModal();
    $("workspace-new-name").focus();
  };
  $("workspace-cancel").onclick = () => $("workspace-dialog").close();
  $("workspace-form").onsubmit = (ev) => {
    ev.preventDefault();
    $("workspace-error").hidden = true;
    command({ type: "addWorkspace", name: $("workspace-new-name").value.trim(), ...newSpace });
  };

  // MARK: Reordering projects

  // Within its workspace; dropped on a workspace's icon, it moves there.
  // Mouse: drag the name. Touch: hold it, then drag (a plain drag scrolls the list).
  function armReorder(head, toggle, key) {
    toggle.addEventListener("pointerdown", (ev) => {
      if (ev.button || drag) return;
      const touch = ev.pointerType !== "mouse";
      let timer = null, started = false;
      const start = () => {
        started = true;
        const line = el("div", "drop-line");
        $("sessions").append(line);
        head.classList.add("dragging");
        drag = { head, key, line, index: -1, target: null };
        if (touch && navigator.vibrate) navigator.vibrate(10);
        dragTo(ev.clientX, ev.clientY);
      };
      const cleanup = () => {
        clearTimeout(timer);
        document.removeEventListener("pointermove", move);
        document.removeEventListener("pointerup", end);
        document.removeEventListener("pointercancel", end);
      };
      const move = (e) => {
        if (e.pointerId !== ev.pointerId) return;
        if (!started) {
          if (Math.hypot(e.clientX - ev.clientX, e.clientY - ev.clientY) <= 8) return;
          if (touch) { cleanup(); return; }
          start();
        }
        dragTo(e.clientX, e.clientY);
      };
      const end = (e) => {
        if (e.pointerId !== ev.pointerId) return;
        cleanup();
        if (started) endDrag(e.type === "pointerup");
      };
      document.addEventListener("pointermove", move);
      document.addEventListener("pointerup", end);
      document.addEventListener("pointercancel", end);
      if (touch) timer = setTimeout(start, 350);
    });
  }

  function dragTo(x, y) {
    const list = $("sessions");
    const box = list.getBoundingClientRect();
    const dot = catalog.spaces && !drag.key.startsWith("cwd:")
      ? document.elementFromPoint(x, y)?.closest('#space-dots .space-dot:not([data-space=""])') : null;
    if (dot !== drag.target) {
      drag.target?.classList.remove("drop");
      dot?.classList.add("drop");
      drag.target = dot;
    }
    drag.line.hidden = !!dot;
    if (dot) return;
    if (y > box.bottom + 8) { drag.index = -1; drag.line.hidden = true; return; }
    if (y < box.top + 40) list.scrollTop -= 14;
    else if (y > box.bottom - 40) list.scrollTop += 14;
    const mates = [...list.querySelectorAll(".group")].filter((h) => h.dataset.space === drag.head.dataset.space);
    const others = mates.filter((h) => h !== drag.head);
    const mid = (h) => { const r = h.getBoundingClientRect(); return r.top + r.height / 2; };
    drag.index = others.filter((h) => mid(h) < y).length;
    // After the last one: where its section ends.
    let last = mates[mates.length - 1];
    while (last.nextElementSibling && !last.nextElementSibling.matches(".space-head, .drop-line, .group[data-space=home]")) last = last.nextElementSibling;
    const top = drag.index < others.length ? others[drag.index].offsetTop : last.offsetTop + last.offsetHeight;
    drag.line.style.top = `${top}px`;
  }

  function endDrag(commit) {
    const { head, key, line, index, target } = drag;
    const shown = [...$("sessions").querySelectorAll(".group")]
      .filter((h) => h.dataset.space === head.dataset.space).map((h) => h.dataset.key);
    line.remove();
    target?.classList.remove("drop");
    head.classList.remove("dragging");
    drag = null;
    dragEndedAt = Date.now();
    if (commit && target) {
      moveProject(key, target.dataset.space);
    } else if (commit && index >= 0) {
      const moved = shown.filter((k) => k !== key);
      moved.splice(index, 0, key);
      // Projects of other workspaces keep their places.
      const visible = new Set(shown);
      let i = 0;
      projectOrder = allGroupKeys.map((k) => (visible.has(k) ? moved[i++] : k));
      store.set("projectOrder", JSON.stringify(projectOrder));
    }
    renderPending = false;
    render();
  }

  // Once a project is held, the finger moves it instead of scrolling the list.
  $("sessions").addEventListener("touchmove", (e) => { if (drag) e.preventDefault(); }, { passive: false });
  $("sessions").addEventListener("contextmenu", (e) => {
    if (drag || Date.now() - dragEndedAt < 500) { e.preventDefault(); e.stopPropagation(); }
  }, true);

  function render() {
    // Redrawing would take the dragged header from under the finger.
    if (drag) { renderPending = true; return; }
    if ($("ideas-dialog").open) drawIdeas();
    const list = $("sessions");
    list.replaceChildren();

    // Every saved session (not archived), plus live ones the app hasn't saved yet.
    const ids = new Set([...catalog.sessions.map((s) => s.id), ...[...live.values()].filter((s) => s.running).map((s) => s.id)]);
    const rows = [...ids].map(view);
    const byProject = new Map();
    for (const v of rows) {
      const key = groupKeyOf(v);
      if (!byProject.has(key)) byProject.set(key, []);
      byProject.get(key).push(v);
    }

    let groups = catalog.projects
      .map((p) => ({ id: p.id, name: p.name, workspaceID: p.workspaceID, items: byProject.get(p.id) || [] }));
    // Sessions started elsewhere whose folder is not a project yet.
    for (const [key, items] of byProject) {
      if (key.startsWith("cwd:")) groups.push({ id: null, name: projectName(items[0]), items });
    }
    const groupOf = new Map(groups.map((g) => [groupKey(g), g]));
    allGroupKeys = byProjectOrder([...groupOf.keys()]);
    groups = allGroupKeys.map((k) => groupOf.get(k));
    // Last, and in every workspace: it belongs to none.
    if (byProject.has("home")) groups.push({ id: null, home: true, name: t("noProject"), items: byProject.get("home") });
    // As the app does on load: a project of no known workspace belongs to the first one.
    const spaceIDs = new Set(catalog.workspaces.map((w) => w.id));
    for (const g of groups) g.spaceID = g.home ? "home" : !g.id ? "" : spaceIDs.has(g.workspaceID) ? g.workspaceID : catalog.workspaces[0]?.id || "";
    renderWorkspaces(groups);
    // All of them: one section per workspace, and the folders that are not a project at the end.
    const sections = !workspace && catalog.workspaces.length > 1;
    if (sections) {
      groups = [...catalog.workspaces.map((w) => w.id), "", "home"].flatMap((id) => groups.filter((g) => g.spaceID === id));
    } else if (workspace) {
      groups = groups.filter((g) => g.spaceID === workspace || g.home);
    }

    $("add-project").hidden = !catalog.manage;
    if (!groups.some((g) => !g.home)) {
      list.append(el("p", "none", loaded ? t(workspace && catalog.spaces ? "emptyWorkspace" : "noSessions")
        : t(unreachable ? "machineUnreachable" : "machineConnecting", { name: machineName(machine), origin: machine, here: home })));
    }
    let section = null;
    for (const g of groups) {
      if (sections && g.spaceID !== section) {
        section = g.spaceID;
        if (!g.home) list.append(spaceHead(catalog.workspaces.find((w) => w.id === section), groups.filter((o) => o.spaceID === section)));
      }
      if (sections && !g.home && collapsed.has(`ws:${g.spaceID}`)) continue;
      const key = groupKey(g);
      const folded = collapsed.has(key);
      const head = el("div", sections && g.home ? "group apart" : "group");
      head.dataset.key = key;
      head.dataset.space = g.spaceID;
      const toggle = el("button", "group-toggle");
      toggle.setAttribute("aria-expanded", String(!folded));
      toggle.title = folded ? t("expand") : t("collapse");
      toggle.innerHTML = chevronIcon;
      toggle.append(el("span", "group-name", g.name));
      if (folded) addRunningCount(toggle, g.items);
      toggle.onclick = () => {
        if (Date.now() - dragEndedAt < 400) return;  // the end of a drag, not a click
        toggleFold(key);
      };
      head.append(toggle);
      if (!g.home) armReorder(head, toggle, key);
      else if (catalog.home) {
        const add = el("button", "icon-btn");
        add.innerHTML = plusIcon;
        add.title = t("homeShell");
        add.setAttribute("aria-label", add.title);
        add.onclick = (ev) => { ev.stopPropagation(); newHomeShell(); };
        head.append(add);
      }
      if (g.id && catalog.presets.length) {
        const add = el("button", "icon-btn");
        add.innerHTML = plusIcon;
        add.setAttribute("aria-label", `${t("newIn")} ${g.name}`);
        add.title = t("newSession");
        add.setAttribute("aria-haspopup", "menu");
        add.onclick = (ev) => { ev.stopPropagation(); openPresetMenu(add, g); };
        head.append(add);
      }
      if (g.id) {
        const tasks = cronsOf(g.id);
        if (tasks.length) {
          const on = tasks.filter((c) => c.enabled).length;
          const clock = el("button", "icon-btn cron-count");
          clock.innerHTML = clockIcon;
          clock.append(String(on));
          clock.title = t("cronsCount", { n: on });
          clock.setAttribute("aria-label", `${t("cronsCount", { n: on })}: ${g.name}`);
          clock.onclick = (ev) => { ev.stopPropagation(); openCrons(g); };
          head.append(clock);
        }
        const open = ideasOf(g.id).filter((i) => i.state !== "done");
        if (open.length) {
          const bulb = el("button", "icon-btn cron-count");
          bulb.innerHTML = bulbIcon;
          bulb.append(String(open.length));
          bulb.title = t("ideasCount", { n: open.length });
          bulb.setAttribute("aria-label", `${t("ideasCount", { n: open.length })}: ${g.name}`);
          bulb.onclick = (ev) => { ev.stopPropagation(); openIdeas(g); };
          head.append(bulb);
        }
        // Projects themselves are managed elsewhere; here only what belongs to one project.
        const actions = () => [
          { label: t("ideas"), run: () => openIdeas(g) },
          { label: t("crons"), run: () => openCrons(g) },
          ...(catalog.sbx ? [{ label: t("sandboxes"), run: () => openSandboxes(g) }] : []),
          ...(catalog.spaces && catalog.workspaces.length > 1 ? ["-", { note: t("moveToWorkspace") }] : []),
          ...(catalog.spaces ? catalog.workspaces.filter((w) => w.id !== g.spaceID) : [])
            .map((w) => ({ label: w.name, space: w, run: () => moveProject(g.id, w.id) })),
        ];
        // A button too: a touch screen has no right click.
        const more = el("button", "icon-btn");
        more.innerHTML = moreIcon;
        more.setAttribute("aria-label", `${t("projectActions")}: ${g.name}`);
        more.title = t("projectActions");
        more.setAttribute("aria-haspopup", "menu");
        more.onclick = (ev) => { ev.stopPropagation(); showMenu(`g:${g.id}`, g.name, actions(), more); };
        head.append(more);
        head.oncontextmenu = (ev) => {
          ev.preventDefault();
          showMenu(`g:${g.id}`, g.name, actions(), { x: ev.clientX, y: ev.clientY });
        };
      }
      list.append(head);
      if (folded) continue;
      // Pinned first (as in the app; workers only among their siblings), then running, then stopped; each by creation.
      g.items.sort((a, b) => (b.pinned - a.pinned) || (b.running - a.running) || (a.createdAt - b.createdAt));
      // Workers right under the session that started them, when it is in the same project.
      const inGroup = new Set(g.items.map((v) => v.id));
      const workersOf = (id) => g.items.filter((w) => w.parentID === id);
      for (const v of g.items) {
        if (v.parentID && inGroup.has(v.parentID) && v.parentID !== v.id) continue;
        list.append(row(v, workersOf(v.id)));
        for (const w of workersOf(v.id)) list.append(row(w, [], true));
      }
    }

    shownPanes().forEach(renderPane);
    renderOpen();
    const v = current && known(current) ? view(current) : null;
    $("keys").hidden = !(v && v.running && matchMedia("(pointer: coarse)").matches);
    document.title = v ? `${v.title} — Terminaly` : "Terminaly";
    renderUsage();
  }

  function renderPane({ index, root, parts }) {
    const id = slots[index];
    const v = id && known(id) ? view(id) : null;
    root.classList.toggle("active", index === active);
    root.setAttribute("aria-label", v ? v.title : t("empty"));
    parts.name.textContent = v ? v.title : "";
    parts.status.textContent = v ? `${t(v.status)} · ${projectName(v)}` : "";
    parts.dot.dataset.status = v ? (v.running ? v.status : "exited") : "";
    parts.dot.hidden = !v;
    parts.permission.hidden = !(v && v.permission);
    parts.stopped.hidden = !(v && !v.running && v.projectID);
    parts.resume.hidden = !(v && v.resumable);
    parts.restart.textContent = v && v.resumable ? t("startFresh") : t("start");
    parts.restart.className = v && v.resumable ? "secondary" : "primary";
    parts["empty-text"].textContent = v && !v.running ? t("stoppedEmpty") : t("empty");
    parts.voice.hidden = !(v && v.running);
    parts.pause.hidden = !(v && v.running);
    parts.pause.textContent = v && v.status === "paused" ? t("resume") : t("pause");
    const many = paneCount() > 1;
    parts.zoom.hidden = !(v && (many || zoomedFrom));
    parts.zoom.title = many ? t("zoomWindow") : zoomedFrom ? t("unzoomWindow", { n: zoomedFrom.layout }) : "";
    parts.zoom.setAttribute("aria-label", parts.zoom.title);
    parts.zoom.querySelector("path").setAttribute("d", many
      ? "M9.5 2.5h4v4M13.5 2.5 9 7M6.5 13.5h-4v-4M2.5 13.5 7 9" : "M13 7H9V3M9 7l4.5-4.5M3 9h4v4M7 9l-4.5 4.5");
    if (!v) {
      parts.card.hidden = true;
      parts.empty.hidden = false;
    }
  }

  // MARK: Open sessions, on the right

  /// All that are running, of every workspace, by creation: none changes place when its status does.
  function openSessions() {
    return [...live.values()].filter((s) => s.running).map((s) => view(s.id))
      .sort((a, b) => (a.createdAt - b.createdAt) || (a.id < b.id ? -1 : 1));
  }

  const openRows = new Map();  // id → its button, kept between redraws so that a click is never lost

  function renderOpen() {
    const list = $("windows-list");
    const open = openSessions();
    const ids = new Set(open.map((v) => v.id));
    for (const [id, row] of openRows) if (!ids.has(id)) { row.remove(); openRows.delete(id); }
    open.forEach((v, i) => {
      let row = openRows.get(v.id);
      if (!row) openRows.set(v.id, row = openRow(v.id));
      if (list.children[i] !== row) list.insertBefore(row, list.children[i] || null);
      const [dot, text, short] = row.children;
      dot.dataset.status = v.status;
      text.firstChild.textContent = v.title;
      const [status, project] = text.lastChild.children;
      status.textContent = t(v.status);
      status.dataset.status = v.status;
      project.textContent = ` · ${projectName(v)}`;
      short.textContent = initials(v.title);
      row.title = windowsFolded ? "" : [v.title, v.activity ? `${t(v.status)} · ${v.activity}` : t(v.status), projectName(v)].join("\n");
      row.setAttribute("aria-label", `${v.title}, ${t(v.status)}, ${projectName(v)}`);
      row.setAttribute("aria-current", String(v.id === current));
      row.dataset.shown = String(!!paneOf(v.id));
    });
    if (peeked) fillPeek();
    $("windows-count").textContent = open.length || "";
    $("windows-none").hidden = !loaded || open.length > 0;
    for (const b of $("layouts").children) b.setAttribute("aria-pressed", String(Number(b.dataset.layout) === layout));
  }

  // Folded, a row is two letters: pointing at it shows a card with the rest.
  let peeked = null;   // the session in the card
  let peekTimer = null;

  function peek(id) {
    clearTimeout(peekTimer);
    if (!windowsFolded) return;
    // At once when going from a row to the next one.
    peekTimer = setTimeout(() => { peeked = id; fillPeek(); }, peeked ? 0 : 150);
  }
  function hidePeek() {
    clearTimeout(peekTimer);
    peeked = null;
    $("peek").hidden = true;
  }

  function fillPeek() {
    const row = openRows.get(peeked);
    if (!row || !windowsFolded) return hidePeek();
    const v = view(peeked), info = live.get(peeked), used = usage.get(peeked);
    const space = catalog.workspaces.find((w) => w.id === catalog.projects.find((p) => p.id === v.projectID)?.workspaceID);
    const project = el("div", "peek-project");
    if (space) {
      const badge = tinted(el("span", "space-icon"), space.color);
      badge.innerHTML = spaceIcon(space.symbol);
      project.append(badge);
    }
    project.append(el("span", null, projectName(v)));
    const status = el("div", "peek-status");
    status.dataset.status = v.status;
    const dot = el("span", "dot");
    dot.dataset.status = v.status;
    status.append(dot, el("span", null, v.permission ? t("permission") : t(v.status)));
    const facts = el("dl", "peek-facts");
    const fact = (key, value) => { if (value) facts.append(el("dt", null, t(key)), el("dd", null, value)); };
    fact("peekAgent", (info.command || t("shell")).trim().split(/\s+/)[0].split("/").pop());
    fact("peekBranch", info.branch);
    fact("peekSince", agoText(info.createdAt));
    fact("peekUsage", used && `${fmtMemory(used.memory)} · CPU ${fmtCPU(used.cpu)}`);
    const card = $("peek");
    card.replaceChildren(project, el("div", "peek-title", v.title), status);
    if (v.activity) card.append(el("div", "peek-activity", v.activity));
    card.append(facts);
    card.hidden = false;
    const at = row.getBoundingClientRect(), middle = at.top + at.height / 2;
    const top = Math.max(8, Math.min(innerHeight - card.offsetHeight - 8, middle - card.offsetHeight / 2));
    card.style.top = `${top}px`;
    card.style.right = `${innerWidth - at.left + 12}px`;
    card.style.setProperty("--tip", `${middle - top}px`);
  }

  /// "2 hours ago", from the host's seconds since 2001.
  function agoText(seconds) {
    if (!seconds) return "";
    const minutes = Math.max(0, Math.round((Date.now() / 1000 - 978307200 - seconds) / 60));
    const [n, unit] = minutes < 1 ? [0, "second"] : minutes < 60 ? [minutes, "minute"] : minutes < 1440 ? [Math.floor(minutes / 60), "hour"] : [Math.floor(minutes / 1440), "day"];
    return new Intl.RelativeTimeFormat(lang, { numeric: unit === "day" || !n ? "auto" : "always" }).format(-n, unit);
  }
  $("windows-list").addEventListener("scroll", hidePeek, { passive: true });

  function initials(title) {
    const words = title.split(/[^\p{L}\p{N}]+/u).filter(Boolean);
    return (words.length > 1 ? [...words[0]][0] + [...words[1]][0] : [...(words[0] || title)].slice(0, 2).join("")).toUpperCase();
  }

  function openRow(id) {
    const row = el("button", "row");
    const text = el("span", "row-text");
    const sub = el("span", "row-sub");
    sub.append(el("span"), el("span"));
    text.append(el("span", "row-title"), sub);
    row.append(el("span", "dot"), text, el("span", "window-short"));
    row.onclick = () => select(id);
    row.onpointerenter = (ev) => { if (ev.pointerType !== "touch" && !ev.buttons) peek(id); };
    row.onpointerleave = hidePeek;
    row.onfocus = () => { if (row.matches(":focus-visible")) peek(id); };
    row.onblur = hidePeek;
    row.oncontextmenu = (ev) => {
      ev.preventDefault();
      hidePeek();
      openSessionMenu(id, { x: ev.clientX, y: ev.clientY });
    };
    // Dragged to a window it opens there. Not by finger: that scrolls the list.
    row.onpointerdown = (ev) => {
      if (ev.button !== 0 || ev.pointerType === "touch") return;
      const from = { x: ev.clientX, y: ev.clientY };
      let moving = false, target = null;
      const move = (e) => {
        if (!moving && Math.hypot(e.clientX - from.x, e.clientY - from.y) < 6) return;
        moving = true;
        hidePeek();
        document.body.classList.add("moving");
        const over = document.elementFromPoint(e.clientX, e.clientY)?.closest(".pane");
        target = panes.find((p) => p.root === over) || null;
        for (const p of panes) p.root.classList.toggle("drop", p === target);
      };
      const end = (e) => {
        removeEventListener("pointermove", move);
        removeEventListener("pointerup", end);
        removeEventListener("pointercancel", end);
        document.body.classList.remove("moving");
        for (const p of panes) p.root.classList.remove("drop");
        if (e.type !== "pointerup" || !target || !isRunning(id)) return;
        zoomedFrom = null;
        place(target.index, id);
        active = target.index;
        select(id);
      };
      addEventListener("pointermove", move);
      addEventListener("pointerup", end);
      addEventListener("pointercancel", end);
    };
    return row;
  }

  for (const b of $("layouts").children) {
    const n = Number(b.dataset.layout);
    b.title = n === 1 ? t("oneWindow") : t("nWindows", { n });
    b.setAttribute("aria-label", b.title);
    b.onclick = () => setLayout(n);
  }

  function foldWindows(folded) {
    windowsFolded = folded;
    hidePeek();
    $("windows").classList.toggle("folded", folded);
    const label = t(folded ? "unfoldWindows" : "foldWindows");
    $("windows-fold").title = label;
    $("windows-fold").setAttribute("aria-label", label);
    applySidebarWidth();
  }
  $("windows-fold").onclick = () => { foldWindows(!windowsFolded); render(); browserStore.set("windowsFolded", String(windowsFolded)); };
  foldWindows(windowsFolded);

  function toggleFold(key) {
    if (!collapsed.delete(key)) collapsed.add(key);
    store.set("collapsed", JSON.stringify([...collapsed]));
    render();
  }

  /// Folded: still show how many are running and whether one is waiting for you.
  function addRunningCount(toggle, items) {
    const running = items.filter((v) => v.running);
    if (!running.length) return;
    const count = el("span", "group-count");
    if (running.some((v) => v.status === "needsInput")) {
      const d = el("span", "dot");
      d.dataset.status = "needsInput";
      count.append(d);
    }
    count.append(String(running.length));
    toggle.append(count);
  }

  /// Heading of a workspace when all are listed; none for the folders that are not a project.
  function spaceHead(space, groups) {
    const key = `ws:${space ? space.id : ""}`;
    const folded = collapsed.has(key);
    const head = el("button", "space-head");
    head.setAttribute("aria-expanded", String(!folded));
    head.title = folded ? t("expand") : t("collapse");
    if (space) {
      const badge = tinted(el("span", "space-icon"), space.color);
      badge.innerHTML = spaceIcon(space.symbol);
      head.append(badge);
    }
    head.append(el("span", "group-name", space ? space.name : t("otherFolders")));
    if (folded) addRunningCount(head, groups.flatMap((g) => g.items));
    head.insertAdjacentHTML("beforeend", chevronIcon);
    head.onclick = () => toggleFold(key);
    return head;
  }

  function row(v, workers = [], isWorker = false) {
    const wrap = el("div", isWorker ? "row-wrap worker" : "row-wrap");
    const r = el("button", "row");
    r.setAttribute("aria-current", v.id === current ? "true" : "false");
    r.dataset.shown = String(!!paneOf(v.id));
    r.dataset.stopped = String(!v.running);
    r.onclick = () => select(v.id);
    r.oncontextmenu = (ev) => {
      ev.preventDefault();
      openSessionMenu(v.id, { x: ev.clientX, y: ev.clientY });
    };
    const dot = el("span", "dot");
    dot.dataset.status = v.running ? v.status : "exited";
    const text = el("span", "row-text");
    const title = el("span", "row-title", v.title);
    if (v.sandbox) {
      const badge = el("span", "badge", t("sandbox"));
      badge.title = v.sandbox;
      title.append(" ", badge);
    }
    text.append(title);
    const sub = el("span", "row-sub", v.activity ? `${t(v.status)} · ${v.activity}` : t(v.status));
    if (v.activity) sub.title = v.activity;
    sub.dataset.status = v.status;
    text.append(sub);
    if (workers.length) {
      // "Needs input 1 · Working 3": what needs you first.
      const line = el("span", "row-sub row-workers");
      for (const status of ["needsInput", "working", "starting", "idle", "paused", "exited", "stopped"]) {
        const n = workers.filter((w) => w.status === status).length;
        if (!n) continue;
        if (line.childNodes.length) line.append(" · ");
        const part = el("span", null, `${t(status)} ${n}`);
        part.dataset.status = status;
        line.append(part);
      }
      text.append(line);
    }
    r.append(dot, text);
    if (v.pinned) {
      const pin = el("span", "row-pin");
      pin.innerHTML = pinIcon;
      pin.title = t("pinned");
      pin.setAttribute("role", "img");
      pin.setAttribute("aria-label", t("pinned"));
      r.append(pin);
    }

    const more = el("button", "icon-btn more");
    more.innerHTML = moreIcon;
    more.setAttribute("aria-label", `${t("moreActions")}: ${v.title}`);
    more.title = t("moreActions");
    more.setAttribute("aria-haspopup", "menu");
    more.setAttribute("aria-expanded", String(menuOwner === `s:${v.id}`));
    more.onclick = (ev) => { ev.stopPropagation(); openSessionMenu(v.id, more); };
    wrap.append(r, more);
    return wrap;
  }

  // MARK: Menus

  /// The same actions as the session menu in the app, minus the ones that only make sense there.
  function sessionActions(id) {
    const v = view(id);
    const items = [];
    if (id !== current) items.push({ label: t("open"), run: () => select(id) });
    if (v.running) {
      items.push({ label: v.status === "paused" ? t("continue") : t("pause"), run: () => togglePause(id) });
      if (v.projectID) items.push({ label: t("restart"), run: () => restart(id, false) });
      items.push("-", { label: t("stop"), danger: true, run: () => stop(id) });
    } else if (v.projectID) {
      if (v.resumable) items.push({ label: t("resumeConversation"), run: () => { select(id); start(id, true); } });
      items.push({ label: v.resumable ? t("startFresh") : t("start"), run: () => { select(id); start(id, false); } });
    }
    // Only a session the app has saved: the app is who forgets it.
    if (catalog.manage && saved(id)) {
      if (items.length) items.push("-");
      items.push({ label: t("deleteSession"), danger: true, run: () => deleteSession(id) });
    }
    return items;
  }

  function deleteSession(id) {
    const v = view(id);
    const team = workerIDs(id);
    const text = [t("confirmDelete", { title: v.title })];
    if (v.running || team.some((w) => view(w).running)) text.push(t("confirmDeleteRunning"));
    if (team.length) text.push(t("confirmDeleteWorkers", { n: team.length }));
    if (confirm(text.join(" "))) command({ type: "deleteSession", id });
  }

  function addProject(create) {
    command({ type: "addProject", path: $("project-path").value.trim(), name: $("project-name").value.trim(), workspaceID: workspace, create });
  }

  function suggestFolders() {
    command({ type: "listDirs", path: $("project-path").value });
  }

  function openAddProject() {
    $("project-form").reset();
    $("project-error").hidden = true;
    $("project-path").value = "~/";
    $("project-dialog").showModal();
    suggestFolders();
  }
  $("add-project").onclick = (ev) => {
    if (!catalog.home) return openAddProject();
    ev.stopPropagation();
    showMenu("add", null, [
      { label: t("homeShell"), run: newHomeShell },
      "-", { label: `${t("addProject")}…`, run: openAddProject },
    ], $("add-project"));
  };
  $("project-path").oninput = suggestFolders;
  $("project-cancel").onclick = () => $("project-dialog").close();
  $("project-form").onsubmit = (ev) => {
    ev.preventDefault();
    $("project-error").hidden = true;
    addProject(false);
  };

  let menuOwner = null;

  /// `at` is an element (menu below it) or a point (context menu).
  function showMenu(owner, label, items, at) {
    const menu = $("menu");
    if (!menu.hidden && menuOwner === owner && at instanceof Element) return closeMenu();
    menuOwner = owner;
    menu.replaceChildren();
    if (label) menu.append(el("div", "menu-label", label));
    for (const item of items) {
      if (item === "-") { menu.append(el("hr")); continue; }
      if (item.note) { menu.append(el("div", "menu-note", item.note)); continue; }
      const b = el("button", item.danger ? "danger" : null, item.label);
      if (item.checked === undefined) {
        b.setAttribute("role", "menuitem");
      } else {
        b.setAttribute("role", "menuitemcheckbox");
        b.setAttribute("aria-checked", String(item.checked));
        b.prepend(el("span", "check", item.checked ? "✓" : ""));
      }
      if (item.space) {
        const badge = tinted(el("span", "space-icon"), item.space.color);
        badge.innerHTML = spaceIcon(item.space.symbol);
        b.prepend(badge);
      }
      if (item.detail) b.append(el("span", "cmd", item.detail));
      // `keep`: the item changes something inside the menu, which redraws itself.
      b.onclick = (ev) => { ev.stopPropagation(); if (!item.keep) closeMenu(); item.run(); };
      menu.append(b);
    }
    menu.hidden = false;
    const w = menu.offsetWidth, h = menu.offsetHeight;
    let x, y;
    if (at instanceof Element) {
      const r = at.getBoundingClientRect();
      x = r.left;
      y = r.bottom + h + 8 > innerHeight ? r.top - h - 4 : r.bottom + 4;
      at.setAttribute("aria-expanded", "true");
    } else {
      x = at.x;
      y = at.y + h + 8 > innerHeight ? at.y - h : at.y;
    }
    menu.style.left = `${Math.max(8, Math.min(x, innerWidth - w - 8))}px`;
    menu.style.top = `${Math.max(8, y)}px`;
    menu.querySelector("button")?.focus();
  }

  function openSessionMenu(id, at) {
    const items = sessionActions(id);
    // Claude Code only, and only sessions the app has saved: the bridge takes the folder from there.
    if ((saved(id)?.command || "").split(/\s+/)[0] === "claude") {
      items.push("-", { label: t("mcp"), keep: true, run: () => openMCPMenu(id, at) });
    }
    if (isRunning(id)) items.push("-", { label: t("voiceMenu"), run: () => openVoice() });
    if (items.length) showMenu(`s:${id}`, view(id).title, items, at);
  }

  // The MCP servers Claude Code starts in the session's folder, each with its switch for that project.
  let mcpMenu = null; // { id, at, servers, changed, error }

  function openMCPMenu(id, at) {
    mcpMenu = { id, at, servers: null, changed: false, error: null };
    command({ type: "mcp", id });
    renderMCPMenu();
  }

  function renderMCPMenu() {
    const m = mcpMenu;
    const sourceName = (s) => s.source === "plugin" ? t("mcpPlugin", { name: s.plugin }) : s.source === "user" ? t("mcpUser")
      : s.source === "local" ? t("mcpLocal") : ".mcp.json";
    const items = [];
    if (!m.servers) items.push({ note: t("mcpLoading") });
    else if (!m.servers.length) items.push({ note: t("mcpNone") });
    for (const s of m.servers || []) {
      items.push({ label: s.label, detail: sourceName(s), checked: s.enabled, keep: true,
        run: () => command({ type: "mcpSet", id: m.id, name: s.name, enabled: !s.enabled }) });
    }
    if (m.error) items.push({ note: m.error });
    if (m.changed) {
      const v = view(m.id);
      items.push("-", { note: v.running ? t("mcpNote") : t("mcpNoteStopped") });
      if (v.running) items.push({ label: t("mcpRestart"), run: () => restart(m.id, v.resumable) });
    }
    menuOwner = null; // a redraw, not a second click on the button that opened it
    showMenu(`m:${m.id}`, `${t("mcp")} · ${view(m.id).title}`, items, m.at);
  }

  function onMCP(msg) {
    const m = mcpMenu;
    if (!m || msg.id !== m.id || menuOwner !== `m:${m.id}`) return;
    m.servers = msg.servers || [];
    m.changed = m.changed || !!msg.changed;
    m.error = !msg.error ? null : msg.error === "busy" ? t("mcpBusy") : t("mcpFailed");
    renderMCPMenu();
  }

  function openPresetMenu(anchor, group) {
    const items = catalog.presets.map((p) => ({ label: p.label || t("shell"), detail: p.command, run: () => newSession(group.id, p.id) }));
    if (catalog.sbx) {
      items.push("-");
      for (const agent of ["claude", "codex"]) {
        const name = agent[0].toUpperCase() + agent.slice(1);
        items.push({ label: t("inSandbox", { agent: name }), run: () => command({ type: "new", projectID: group.id, sandbox: agent, ...gridSize() }) });
      }
    }
    showMenu(`p:${group.id}`, `${t("newIn")} ${group.name}`, items, anchor);
  }

  // MARK: Scheduled tasks

  // What the session host keeps: every project's tasks, sent again whole after each change.
  let crons = [];
  let cronsOld = false;
  let cronsFor = null;
  let cronError = null;
  const clockIcon = '<svg viewBox="0 0 16 16" width="13" height="13" aria-hidden="true"><circle cx="8" cy="8" r="5.6" fill="none" stroke="currentColor" stroke-width="1.5"/><path d="M8 4.8V8l2.1 1.4" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/></svg>';

  function loadCrons() {
    send({ type: "cronList" }, (r) => {
      // A host from before scheduled tasks answers "unknown request".
      cronsOld = !!r.error;
      crons = r.crons || [];
      refreshCrons();
    });
  }

  function refreshCrons() {
    render();
    if ($("crons-dialog").open) drawCrons();
  }

  // A task names its project by its folder.
  function cronsOf(projectID) {
    const path = (catalog.projects || []).find((p) => p.id === projectID)?.path;
    return path ? crons.filter((c) => c.folder === path) : [];
  }

  // The host sends dates as seconds since 2001.
  const cronDate = (v) => (v == null ? null : new Date((v + 978307200) * 1000));
  const cronWhen = (d) => d.toLocaleString(undefined, { dateStyle: "medium", timeStyle: "short" });

  // The schedule in words for the common shapes; otherwise the expression itself.
  function cronSummary(job) {
    if (job.at != null) return t("cronOnce", { when: cronWhen(cronDate(job.at)) });
    const schedule = job.schedule || "";
    const f = schedule.trim().split(/\s+/);
    if (f.length !== 5 || f[3] !== "*") return schedule;
    const [minute, hour, day, , weekday] = f;
    const int = (v) => (/^\d+$/.test(v) ? Number(v) : null);
    const every = (v) => (/^\*\/\d+$/.test(v) ? Number(v.slice(2)) : null);
    if (hour === "*" && day === "*" && weekday === "*") {
      if (minute === "*") return t("cronEveryMinute");
      if (every(minute) != null) return t("cronEveryMinutes", { n: every(minute) });
      if (int(minute) != null) return t("cronHourly", { n: int(minute) });
      return schedule;
    }
    if (minute === "0" && every(hour) != null && day === "*" && weekday === "*") return t("cronEveryHours", { n: every(hour) });
    const m = int(minute), h = int(hour);
    if (m == null || h == null || h > 23 || m > 59) return schedule;
    const time = new Date(2001, 0, 1, h, m).toLocaleTimeString(undefined, { timeStyle: "short" });
    if (day === "*" && weekday === "*") return t("cronDaily", { time });
    if (day === "*" && weekday === "1-5") return t("cronWeekdays", { time });
    if (day === "*" && ["0,6", "6,0", "6,7"].includes(weekday)) return t("cronWeekends", { time });
    if (day === "*" && int(weekday) != null && int(weekday) <= 7) {
      // 2001-01-07 was a Sunday, cron's 0. Named in the page's language: it goes inside a sentence.
      const name = new Date(2001, 0, 7 + (int(weekday) % 7)).toLocaleDateString(lang, { weekday: "long" });
      return t("cronWeekly", { day: name, time });
    }
    if (weekday === "*" && int(day) != null) return t("cronMonthly", { n: int(day), time });
    return schedule;
  }

  function cronTiming(job) {
    const summary = cronSummary(job);
    const parts = [summary];
    if (job.schedule && job.schedule !== summary) parts.push(job.schedule);
    if (!job.enabled) parts.push(t("cronOff"));
    // A one-off already says when.
    else if (job.nextRun != null && job.at == null) parts.push(t("cronNext", { when: cronWhen(cronDate(job.nextRun)) }));
    if (job.lastRun != null) parts.push(t("cronLast", { when: cronWhen(cronDate(job.lastRun)) }));
    if (job.runs > 0) parts.push(t("cronRuns", { n: job.runs }));
    return parts.join(" · ");
  }

  function openCrons(group) {
    cronsFor = group.id;
    cronError = null;
    $("crons-title").textContent = t("cronsTitle", { name: group.name });
    drawCrons();
    $("crons-dialog").showModal();
    loadCrons();
  }

  function drawCrons() {
    const body = $("crons-body");
    body.replaceChildren();
    if (cronsOld) return body.append(el("p", "error", t("cronsOld")));
    if (cronError) body.append(el("p", "error", `${t("cronFailed")}: ${cronError}`));
    const tasks = cronsOf(cronsFor);
    if (!tasks.length) body.append(el("p", "changes-note", t("cronsNone")));
    const act = (type, job, extra) => send({ type, id: job.id, ...extra }, (r) => {
      cronError = r.error || null;
      drawCrons();
    });
    for (const job of tasks) {
      const item = el("div", job.enabled ? "cron-row" : "cron-row off");
      const toggle = el("input");
      toggle.type = "checkbox";
      toggle.checked = !!job.enabled;
      toggle.setAttribute("aria-label", t("cronOn", { title: job.title }));
      toggle.onchange = () => act("cronSet", job, { enabled: toggle.checked });
      const text = el("div", "row-text");
      text.append(el("span", "row-title", job.title));
      if (job.purpose) text.append(el("span", "cron-purpose", job.purpose));
      text.append(el("span", "changes-note", cronTiming(job)));
      text.append(el("span", "cron-what", job.prompt ? `${job.command} “${job.prompt}”` : job.command));
      if (job.lastError) text.append(el("p", "error", t("cronLastError", { error: job.lastError })));
      const buttons = el("div", "cron-actions");
      const run = el("button", "secondary", t("cronRun"));
      run.onclick = () => act("cronRun", job);
      buttons.append(run);
      // A run is a session with the task's id.
      if (known(job.id)) {
        const show = el("button", "secondary", t("cronShow"));
        show.onclick = () => { $("crons-dialog").close(); select(job.id); };
        buttons.append(show);
      }
      const remove = el("button", "secondary danger", t("cronDelete"));
      remove.onclick = () => { if (confirm(t("confirmCronRemove", { title: job.title }))) act("cronRemove", job); };
      buttons.append(remove);
      text.append(buttons);
      item.append(toggle, text);
      body.append(item);
    }
  }

  $("crons-close").onclick = () => $("crons-dialog").close();

  // MARK: Ideas

  let ideas = [];
  let ideasOld = false;
  let ideasFor = null;
  let ideaError = null;
  let ideasStale = false;   // changed while one of them was being edited
  const ideaDrafts = new Map();   // what is being written to an idea and not sent yet, kept across redraws
  const ideaWhole = new Set();    // ideas whose whole thread is shown
  const bulbIcon = '<svg viewBox="0 0 16 16" width="13" height="13" aria-hidden="true"><path d="M5.6 10.4C4.4 9.6 3.6 8.3 3.6 6.8a4.4 4.4 0 0 1 8.8 0c0 1.5-.8 2.8-2 3.6v1.2H5.6zM6.4 14h3.2" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round"/></svg>';

  function loadIdeas() {
    send({ type: "ideaList" }, (r) => {
      // A host from before ideas answers "unknown request".
      ideasOld = !!r.error;
      ideas = r.ideas || [];
      refreshIdeas();
    });
  }

  // `render` redraws the open dialog too: a launched idea shows the state of its session.
  const refreshIdeas = () => render();

  // An idea names its project by its folder.
  const projectPath = (projectID) => (catalog.projects || []).find((p) => p.id === projectID)?.path;
  function ideasOf(projectID) {
    const path = projectPath(projectID);
    return path ? ideas.filter((i) => i.folder === path) : [];
  }

  // A launched idea is its session: in progress while it runs, to review once it has stopped.
  function ideaState(idea) {
    if (idea.state !== "launched") return idea.state;
    const info = live.get(idea.id);
    if (!info?.running) return "review";
    return info.status === "needsInput" ? "needsInput" : "running";
  }
  const ideaTitle = (idea) => (idea.text.split("\n")[0] || "").slice(0, 60);

  // The model's questions one by one (`Idea.splitQuestions`): a numbered or bulleted line starts one.
  function splitQuestions(text) {
    const out = [];
    for (const line of text.split("\n").map((l) => l.trim()).filter(Boolean)) {
      if (/^(\d+[.)]|[-*•])\s+/.test(line) || !out.length) out.push(line);
      else out[out.length - 1] += "\n" + line;
    }
    return out;
  }

  function openIdeas(group) {
    ideasFor = group.id;
    ideaError = null;
    $("ideas-title").textContent = t("ideasTitle", { name: group.name });
    $("idea-new").value = "";
    drawIdeas();
    $("ideas-dialog").showModal();
    loadIdeas();
  }

  function drawIdeas() {
    const body = $("ideas-body");
    // Redrawing would take the text from under whoever is writing in it.
    if (body.contains(document.activeElement) && ["TEXTAREA", "INPUT"].includes(document.activeElement.tagName)) { ideasStale = true; return; }
    ideasStale = false;
    body.replaceChildren();
    $("idea-form").hidden = ideasOld;
    if (ideasOld) return body.append(el("p", "error", t("ideasOld")));
    if (ideaError) body.append(el("p", "error", `${t("ideaFailed")}: ${ideaError}`));
    const act = (msg) => send(msg, (r) => {
      ideaError = r.error || null;
      drawIdeas();
    });
    const order = ["needsInput", "review", "running", "merging", "launching", "polishing", "ready", "new", "done"];
    const list = ideasOf(ideasFor).map((idea) => ({ idea, state: ideaState(idea) }))
      .sort((a, b) => order.indexOf(a.state) - order.indexOf(b.state) || b.idea.createdAt - a.idea.createdAt);
    for (const { idea, state } of list) {
      const item = el("div", "idea-row");
      item.dataset.state = state;
      const busy = ["polishing", "launching", "merging"].includes(idea.state);
      const draft = ideaDrafts.get(idea.id) || {};
      const keep = (key, value) => ideaDrafts.set(idea.id, { ...ideaDrafts.get(idea.id), [key]: value });
      const chip = el("span", "idea-state", t(`ideaState_${state}`));
      chip.dataset.state = state;
      const head = el("div", "idea-head");
      head.append(chip);
      if (idea.branch) head.append(el("span", "cron-what", idea.branch));
      else if (idea.merged) head.append(el("span", "changes-note", t("ideaMerged", { branch: idea.merged })));
      if (idea.changes) {
        const c = idea.changes;
        const parts = [c.commits === 1 ? "1 commit" : t("ideaCommits", { n: c.commits })];
        if (c.files) parts.push(c.files === 1 ? t("ideaFile") : t("ideaFiles", { n: c.files }), `+${c.added} −${c.removed}`);
        if (c.uncommitted) parts.push(t("ideaUncommitted"));
        const sum = el("span", "idea-changes", parts.join(" · "));
        if (c.uncommitted) sum.dataset.loose = "1";
        head.append(sum);
      }
      item.append(head);

      // Saved when the field is left, as the idea's text and its brief are one edit each.
      const field = (label, value, key) => {
        const area = el("textarea");
        area.value = value;
        area.rows = Math.min(10, Math.max(2, value.split("\n").length + 1));
        area.spellcheck = false;
        area.readOnly = busy || (key === "brief" && idea.state === "launched");
        area.setAttribute("aria-label", label);
        area.onblur = () => {
          if (area.value.trim() !== value) act({ type: "ideaSet", idea: { ...idea, [key]: area.value } });
          else if (ideasStale) setTimeout(drawIdeas);
        };
        return area;
      };
      if (state === "done") {
        item.append(el("span", "row-title", ideaTitle(idea)));
      } else {
        item.append(field(t("ideaText"), idea.text, "text"));
        if (idea.brief) {
          item.append(el("span", "changes-note", t("ideaBrief")));
          item.append(field(t("ideaBrief"), idea.brief, "brief"));
        }
        // What was said since: its author, the model's questions, the agent's reports. The questions
        // still to answer show below, where they are answered.
        let notes = idea.thread || [];
        if (idea.questions && notes.at(-1)?.who === "model") notes = notes.slice(0, -1);
        const whole = ideaWhole.has(idea.id);
        if (notes.length) {
          const thread = el("div", "idea-thread");
          if (!whole && notes.length > 3) {
            const more = el("button", "idea-more", t("ideaThreadAll"));
            more.type = "button";
            more.onclick = () => { ideaWhole.add(idea.id); drawIdeas(); };
            thread.append(more);
          }
          for (const note of whole ? notes : notes.slice(-3)) {
            const row = el("div", "idea-note");
            row.dataset.who = note.who;
            if (!whole) row.dataset.short = "1";
            row.append(el("span", "idea-who", t(`ideaWho_${note.who}`)), el("span", "idea-said", note.text));
            thread.append(row);
          }
          item.append(thread);
        }
        const say = (text) => {
          ideaDrafts.delete(idea.id);
          document.activeElement?.blur?.();
          act({ type: "ideaSay", id: idea.id, text, ...gridSize() });
        };
        if (idea.questions) {
          item.append(el("span", "idea-asks", t("ideaQuestions")));
          const questions = splitQuestions(idea.questions);
          const answers = draft.answers || [];
          questions.forEach((q, i) => {
            item.append(el("span", "idea-question", q));
            const input = el("input");
            input.type = "text";
            input.placeholder = t("ideaAnswer");
            input.setAttribute("aria-label", `${t("ideaAnswer")}: ${q}`);
            input.value = answers[i] || "";
            input.disabled = busy;
            input.oninput = () => { answers[i] = input.value; keep("answers", answers); };
            item.append(input);
          });
          const answer = el("button", "primary idea-answer", t("ideaAnswerSend"));
          answer.type = "button";
          answer.disabled = busy;
          answer.onclick = () => {
            const text = questions.map((q, i) => ((answers[i] || "").trim() ? `${q}\n→ ${answers[i].trim()}` : null)).filter(Boolean).join("\n\n");
            if (text) say(text);
          };
          item.append(answer);
        } else if (["new", "ready", "launched"].includes(idea.state)) {
          // Where the idea goes on: to the model while there is only a brief, to its agent once launched.
          const follow = el("form", "idea-follow");
          const area = el("textarea");
          area.rows = 1;
          area.placeholder = t(idea.state === "launched" ? "ideaSayAgent" : "ideaSayModel");
          area.setAttribute("aria-label", area.placeholder);
          area.value = draft.say || "";
          area.oninput = () => keep("say", area.value);
          // Enter sends on a keyboard; on a phone it is a new line and the button sends.
          area.onkeydown = (ev) => {
            if (ev.key === "Enter" && !ev.shiftKey && !ev.isComposing && !matchMedia("(pointer: coarse)").matches) { ev.preventDefault(); follow.requestSubmit(); }
          };
          const go = el("button", "secondary", t("ideaSend"));
          follow.onsubmit = (ev) => {
            ev.preventDefault();
            if (area.value.trim()) say(area.value.trim());
          };
          follow.append(area, go);
          item.append(follow);
        }
      }
      if (idea.error) item.append(el("p", "error", idea.error));

      const buttons = el("div", "cron-actions");
      const button = (label, cls, run) => {
        const b = el("button", cls, label);
        b.disabled = busy;
        b.onclick = run;
        buttons.append(b);
      };
      if (idea.state === "new" || idea.state === "ready") {
        button(t(idea.brief ? "ideaPolishAgain" : "ideaPolish"), idea.brief ? "secondary" : "primary", () => act({ type: "ideaPolish", id: idea.id }));
        button(t("ideaLaunch"), idea.brief ? "primary" : "secondary", () => act({ type: "ideaLaunch", id: idea.id, ...gridSize() }));
      }
      // Its session has the idea's id.
      if (known(idea.id)) button(t("ideaShow"), "secondary", () => { $("ideas-dialog").close(); select(idea.id); });
      if (idea.state === "launched") {
        if (idea.branch) {
          button(t("ideaMerge"), state === "review" ? "primary" : "secondary", () => {
            if (confirm(t("confirmIdeaMerge", { title: ideaTitle(idea) }))) act({ type: "ideaMerge", id: idea.id });
          });
          // Not while its agent is still at it.
          if (state !== "review") buttons.lastChild.disabled = true;
        }
        button(t("ideaDiscard"), "secondary danger", () => {
          if (confirm(t("confirmIdeaDiscard", { title: ideaTitle(idea) }))) act({ type: "ideaDiscard", id: idea.id });
        });
      }
      if (state === "done") { if (!idea.merged) button(t("ideaReopen"), "secondary", () => act({ type: "ideaSet", idea: { ...idea, state: "new" } })); }
      else if (!busy) button(t("ideaDone"), "secondary", () => act({ type: "ideaSet", idea: { ...idea, state: "done" } }));
      button(t("ideaDelete"), "secondary danger", () => {
        if (confirm(t("confirmIdeaRemove", { title: ideaTitle(idea) }))) act({ type: "ideaRemove", id: idea.id });
      });
      item.append(buttons);
      body.append(item);
    }
  }

  $("idea-form").onsubmit = (ev) => {
    ev.preventDefault();
    const text = $("idea-new").value.trim();
    const folder = projectPath(ideasFor);
    if (!text || !folder) return;
    send({ type: "ideaAdd", idea: { folder, text } }, (r) => {
      ideaError = r.error || null;
      if (!r.error) $("idea-new").value = "";
      drawIdeas();
    });
  };
  $("ideas-close").onclick = () => $("ideas-dialog").close();
  // What changed while a field had the focus shows once it is left.
  $("ideas-body").addEventListener("focusout", () => { if (ideasStale) setTimeout(drawIdeas); });

  // MARK: Sandboxes

  let sandboxesFor = null;

  function openSandboxes(group) {
    sandboxesFor = group.id;
    $("sandboxes-title").textContent = t("sandboxesTitle", { name: group.name });
    $("sandboxes-body").replaceChildren(el("p", "changes-note", t("mcpLoading")));
    $("sandboxes-dialog").showModal();
    command({ type: "sandboxes", projectID: group.id });
  }

  function onSandboxes(msg) {
    if (!$("sandboxes-dialog").open || (msg.projectID && msg.projectID !== sandboxesFor)) return;
    const body = $("sandboxes-body");
    body.replaceChildren();
    if (msg.error) body.append(el("p", "error", `${t("sandboxFailed")}: ${msg.error}`));
    if (!msg.list) return;
    if (!msg.list.length) body.append(el("p", "changes-note", t("sandboxNone")));
    for (const s of msg.list) {
      const running = s.status === "running";
      const item = el("div", "sandbox-row");
      const dot = el("span", "dot");
      dot.dataset.status = running ? "idle" : "exited";
      const text = el("span", "row-text");
      text.append(el("span", "row-title", s.name));
      const session = s.sessionID && known(s.sessionID) ? t("sandboxSession", { title: view(s.sessionID).title }) : t("sandboxNoSession");
      const state = running ? t("sbRunning") : s.status === "stopped" ? t("sbStopped") : s.status;
      text.append(el("span", "row-sub", [state, s.agent, session].filter(Boolean).join(" · ")));
      const act = (type) => {
        body.querySelectorAll("button").forEach((b) => { b.disabled = true; });
        command({ type, projectID: sandboxesFor, name: s.name, ...gridSize() });
      };
      const open = el("button", "primary compact", t("open"));
      open.onclick = () => {
        $("sandboxes-dialog").close();
        // Its session if it has one; otherwise the bridge makes one that goes into the sandbox.
        if (s.sessionID && known(s.sessionID)) {
          select(s.sessionID);
          if (!isRunning(s.sessionID)) start(s.sessionID, false);
        } else {
          command({ type: "sandboxOpen", projectID: sandboxesFor, name: s.name, ...gridSize() });
        }
      };
      const stopBtn = el("button", "secondary compact", t("stop"));
      stopBtn.hidden = !running;
      stopBtn.onclick = () => act("sandboxStop");
      const remove = el("button", "secondary compact danger", t("sbDelete"));
      remove.onclick = () => { if (confirm(t("confirmSandboxRemove", { name: s.name }))) act("sandboxRemove"); };
      item.append(dot, text, open, stopBtn, remove);
      body.append(item);
    }
  }
  $("sandboxes-close").onclick = () => $("sandboxes-dialog").close();

  function closeMenu() {
    $("menu").hidden = true;
    menuOwner = null;
    for (const b of document.querySelectorAll('[aria-haspopup="menu"][aria-expanded="true"]')) b.setAttribute("aria-expanded", "false");
  }

  document.addEventListener("click", (ev) => {
    if (!$("menu").contains(ev.target)) closeMenu();
    if (!$("resources").hidden && !$("resources").contains(ev.target) && !$("usage-btn").contains(ev.target)) toggleResources(false);
  });
  document.addEventListener("keydown", (ev) => {
    if (ev.key !== "Escape") return;
    if (!$("menu").hidden) { closeMenu(); ev.preventDefault(); }
    else if (!$("resources").hidden) { toggleResources(false); ev.preventDefault(); }
  });
  // Scrolling the list moves the rows away from a menu opened on them.
  $("sessions").addEventListener("scroll", closeMenu, { passive: true });

  // MARK: Palette (⌘K): a project or a session of any workspace, found by typing

  let paletteRows = [];   // { group, session? } in the order drawn
  let paletteAt = 0;
  const fold = (s) => s.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();
  const isMac = /Mac|iPhone|iPad/.test(navigator.platform);

  function paletteGroups() {
    const ids = new Set([...catalog.sessions.map((s) => s.id), ...[...live.values()].filter((s) => s.running).map((s) => s.id)]);
    const by = new Map();
    for (const v of [...ids].map(view)) {
      const key = groupKeyOf(v);
      if (!by.has(key)) by.set(key, []);
      by.get(key).push(v);
    }
    const groups = catalog.projects.map((p) => ({ id: p.id, name: p.name, workspaceID: p.workspaceID, items: by.get(p.id) || [] }));
    for (const [key, items] of by) {
      if (key === "home") groups.push({ id: null, home: true, name: t("noProject"), items });
      else if (key.startsWith("cwd:")) groups.push({ id: null, name: projectName(items[0]), items });
    }
    // What needs you first, then what runs.
    const rank = (v) => (v.status === "needsInput" ? 0 : v.running ? 1 : 2);
    for (const g of groups) g.items.sort((a, b) => rank(a) - rank(b) || a.title.localeCompare(b.title));
    const of = new Map(groups.map((g) => [groupKey(g), g]));
    return byProjectOrder([...of.keys()]).map((k) => of.get(k));
  }

  function drawPalette() {
    const words = fold($("palette-input").value).split(/\s+/).filter(Boolean);
    const has = (text) => { const f = fold(text); return words.every((w) => f.includes(w)); };
    const list = $("palette-list");
    list.replaceChildren();
    paletteRows = [];
    for (const g of paletteGroups()) {
      if (paletteRows.length >= 200) break;
      // A project that matches brings all its sessions; otherwise only the sessions that match.
      const items = has(g.name) ? g.items : g.items.filter((v) => has(`${g.name} ${v.title}`));
      if (!has(g.name) && !items.length) continue;
      const head = el("button", "palette-row project");
      head.type = "button";
      head.append(el("span", "palette-title", g.name));
      const space = catalog.workspaces.length > 1 && catalog.workspaces.find((w) => w.id === g.workspaceID);
      head.append(el("span", "row-sub", [space && space.name, String(g.items.length)].filter(Boolean).join(" · ")));
      paletteRows.push({ group: g, node: head });
      list.append(head);
      for (const v of items) {
        const r = el("button", "palette-row");
        r.type = "button";
        const dot = el("span", "dot");
        dot.dataset.status = v.running ? v.status : "exited";
        const sub = el("span", "row-sub", v.activity ? `${t(v.status)} · ${v.activity}` : t(v.status));
        sub.dataset.status = v.status;
        r.append(dot, el("span", "palette-title", v.title), sub);
        paletteRows.push({ group: g, session: v, node: r });
        list.append(r);
      }
    }
    paletteRows.forEach((row, i) => {
      row.node.setAttribute("role", "option");
      row.node.onclick = () => pickPalette(row);
      row.node.onmousemove = () => markPalette(i, false);
    });
    if (!paletteRows.length) list.append(el("p", "none", t("noResults")));
    // With something typed, Enter opens the first session found, not its project.
    const first = words.length ? paletteRows.findIndex((r) => r.session) : -1;
    markPalette(first < 0 ? 0 : first, true);
  }

  function markPalette(i, scroll) {
    if (!paletteRows.length) return;
    paletteAt = (i + paletteRows.length) % paletteRows.length;
    paletteRows.forEach((row, n) => row.node.setAttribute("aria-selected", String(n === paletteAt)));
    if (scroll) paletteRows[paletteAt].node.scrollIntoView({ block: "nearest" });
  }

  /// A session opens; a project is shown in the list, unfolded, in its own workspace.
  function pickPalette(row) {
    $("palette").close();
    const g = row.group;
    const key = groupKey(g);
    if (workspace && !g.home && g.workspaceID !== workspace) {
      workspace = g.id ? g.workspaceID : "";
      store.set("workspace", workspace || null);
    }
    // In the list of all, its section may be folded too.
    const unfolded = [key, `ws:${g.workspaceID || ""}`].filter((k) => collapsed.delete(k));
    if (unfolded.length) store.set("collapsed", JSON.stringify([...collapsed]));
    if (row.session) { select(row.session.id); focusTerminal(); return; }
    if (sidebarFolded) foldSidebar(false);
    // On a phone the list is behind the open session.
    if (getComputedStyle($("sidebar")).display === "none") select(null); else render();
    const head = [...document.querySelectorAll("#sessions .group")].find((h) => h.dataset.key === key);
    if (head) head.scrollIntoView({ block: "start" });
  }

  function openPalette() {
    if ($("palette").open) { $("palette").close(); return; }
    if (document.querySelector("dialog[open]")) return;
    closeMenu();
    $("palette-input").value = "";
    $("palette").showModal();
    drawPalette();
    $("palette-input").focus();
  }

  $("palette-open").onclick = openPalette;
  $("palette-open").title = `${t("search")} (${isMac ? "⌘K" : "Ctrl+K"})`;
  $("palette-input").oninput = drawPalette;
  $("palette-input").onkeydown = (ev) => {
    if (ev.key === "ArrowDown") markPalette(paletteAt + 1, true);
    else if (ev.key === "ArrowUp") markPalette(paletteAt - 1, true);
    else if (ev.key === "Enter") { if (paletteRows[paletteAt]) pickPalette(paletteRows[paletteAt]); }
    else return;
    ev.preventDefault();
  };
  // A click on the backdrop closes it, as with a menu.
  $("palette").onclick = (ev) => { if (ev.target === $("palette")) $("palette").close(); };
  // Before xterm sees the key. Ctrl-K belongs to the shell (kill line) while the terminal has the keys.
  document.addEventListener("keydown", (ev) => {
    if (ev.key.toLowerCase() !== "k" || ev.altKey || ev.shiftKey || $("app").hidden) return;
    const ours = isMac ? ev.metaKey && !ev.ctrlKey : ev.ctrlKey && !ev.metaKey && !document.activeElement?.closest(".terminal");
    if (!ours) return;
    ev.preventDefault();
    ev.stopPropagation();
    openPalette();
  }, true);

  // MARK: Voice dictation: the page records, the bridge turns it into text (OpenRouter, or TinyASR on
  // the Mac) and it is typed here

  const voiceRate = 16000;       // what speech models work with
  const voiceMaxSeconds = 180;   // as much as one message to the bridge may carry
  const voiceLanguages = ["es", "ca", "en", "fr", "de", "it", "pt", "gl", "eu"];
  let recording = null;          // { stop(), cancel() }
  let voiceRequest = 0;
  let voiceWaiting = null;       // { request, done(message) }

  const canRecord = () => !!(window.isSecureContext && navigator.mediaDevices?.getUserMedia && window.MediaRecorder);
  const clock = (s) => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, "0")}`;

  /// Records until `stop()`, `cancel()` or the limit. `finished` gets the recording, or null and the reason.
  function record(tick, finished) {
    let recorder = null, stream = null, timer = null, over = false;
    const chunks = [];
    const release = () => {
      clearInterval(timer);
      for (const track of stream?.getTracks() || []) track.stop();
      if (recording === handle) recording = null;
    };
    const handle = {
      stop() {
        if (recorder?.state === "recording") recorder.stop();  // else the browser is still asking for the microphone
      },
      cancel() { over = true; release(); },
    };
    recording = handle;
    navigator.mediaDevices.getUserMedia({ audio: true }).then((s) => {
      stream = s;
      if (over) return release();
      const started = performance.now();
      recorder = new MediaRecorder(stream, { audioBitsPerSecond: 64000 });
      recorder.ondataavailable = (ev) => chunks.push(ev.data);
      // Also when the system takes the microphone away: what was said until then still counts.
      recorder.onstop = () => {
        if (over) return;
        over = true;
        release();
        finished(new Blob(chunks, { type: recorder.mimeType }));
      };
      recorder.start();
      tick(0);
      timer = setInterval(() => {
        const seconds = (performance.now() - started) / 1000;
        tick(seconds);
        if (seconds >= voiceMaxSeconds) handle.stop();
      }, 250);
    }).catch((e) => {
      if (over) return;
      over = true;
      release();
      finished(null, e.name === "NotAllowedError" ? t("voiceDenied") : e.name === "NotFoundError" ? t("voiceNoMic") : e.message);
    });
    return handle;
  }

  /// Browsers record WebM or MP4 and not every model takes both; all of them take WAV.
  /// Null if there is only silence: some models make words up from it.
  async function toWAV(blob) {
    const audio = await new OfflineAudioContext(1, 1, voiceRate).decodeAudioData(await blob.arrayBuffer());
    const channels = Array.from({ length: audio.numberOfChannels }, (_, i) => audio.getChannelData(i));
    const count = Math.min(audio.length, (voiceMaxSeconds + 2) * voiceRate);
    const out = new DataView(new ArrayBuffer(44 + count * 2));
    const ascii = (at, s) => { for (let i = 0; i < s.length; i++) out.setUint8(at + i, s.charCodeAt(i)); };
    ascii(0, "RIFF"); out.setUint32(4, 36 + count * 2, true); ascii(8, "WAVEfmt ");
    out.setUint32(16, 16, true); out.setUint16(20, 1, true); out.setUint16(22, 1, true);
    out.setUint32(24, voiceRate, true); out.setUint32(28, voiceRate * 2, true);
    out.setUint16(32, 2, true); out.setUint16(34, 16, true);
    ascii(36, "data"); out.setUint32(40, count * 2, true);
    let peak = 0;
    for (let i = 0; i < count; i++) {
      let v = 0;
      for (const c of channels) v += c[i] / channels.length;
      peak = Math.max(peak, Math.abs(v));
      out.setInt16(44 + i * 2, Math.max(-1, Math.min(1, v)) * 0x7fff, true);
    }
    return peak < 0.01 ? null : new Uint8Array(out.buffer);
  }

  function base64(bytes) {
    let s = "";
    for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
    return btoa(s);
  }

  /// `done` gets the bridge's `transcript` message, or one with only `error`. A newer request, or
  /// `voiceWaiting = null`, drops an answer still on its way.
  async function transcribe(blob, engine, done) {
    const request = ++voiceRequest;
    voiceWaiting = { request, done };
    const finish = (msg) => {
      if (voiceWaiting?.request !== request) return;
      voiceWaiting = null;
      done(msg);
    };
    let wav;
    try { wav = await toWAV(blob); } catch (e) { return finish({ error: `${t("voiceFailed")}: ${e.message}` }); }
    if (!wav) return finish({ error: t("voiceNothing") });
    if (!isOpen()) return finish({ error: t("voiceLost") });
    if (voiceWaiting?.request !== request) return;
    command({ type: "transcribe", request, engine, wav: base64(wav), ...(engine === "local" ? { language: localLanguage() } : {}) });
  }

  function onTranscript(msg) {
    if (voiceWaiting?.request !== msg.request) return;
    const { done } = voiceWaiting;
    voiceWaiting = null;
    if (msg.error) msg.error = `${t("voiceFailed")}: ${msg.error}`;
    else if (!msg.text) msg.error = t("voiceNothing");
    done(msg);
  }

  function voiceDisconnected() {
    const waiting = voiceWaiting;
    voiceWaiting = null;
    waiting?.done({ error: t("voiceLost") });
  }

  // Engines. The Mac remembers the one chosen; one never stands in for the other.

  const voiceEngine = () => catalog.voice?.onMac && catalog.voice.engine === "local" ? "local" : "openrouter";
  /// TinyASR has to be told: the one saved, or the language of this page.
  const localLanguage = () => catalog.voice?.localLanguage || lang;

  /// What is missing to use it, or null. A download under way is waited for.
  function engineProblem(engine) {
    if (engine !== "local") return catalog.voice?.hasKey ? null : t("voiceNeedsKey");
    return ["ready", "downloading"].includes(catalog.voice?.onMac?.state) ? null : t("voiceNeedsModel");
  }

  function fillEngines(select, chosen) {
    const { onMac, hasKey } = catalog.voice || {};
    const note = !onMac || onMac.state === "ready" ? "" : ` · ${onMac.state === "downloading" ? `${onMac.progress} %` : t("voiceToDownload")}`;
    const labels = { openrouter: "OpenRouter" + (hasKey ? "" : ` · ${t("voiceNoKeyYet")}`), local: t("voiceLocalName") + note };
    // In place: replacing the options would close a list that is open.
    if (!select.options.length) select.append(...Object.keys(labels).map((value) => Object.assign(el("option"), { value })));
    for (const o of select.options) if (o.textContent !== labels[o.value]) o.textContent = labels[o.value];
    if (chosen) select.value = chosen;
  }

  /// Nothing is sent until "Done", so the engine can still be changed while speaking.
  $("voice-bar-engine").onchange = () => {
    const engine = $("voice-bar-engine").value;
    catalog.voice.engine = engine;
    command({ type: "voiceSet", engine });
    if (engineProblem(engine) && engine === "local") command({ type: "voiceDownload" });
    $("voice-done").focus();
  };

  // Dictating into the open session.

  let dictatingTo = null;

  function showVoiceBar(state) {
    $("voice-bar").hidden = !state;
    if (!state) { dictatingTo = null; return; }
    $("voice-state").textContent = state === "listening" ? t("voiceListening") : voiceWork();
    const engines = $("voice-bar-engine");
    fillEngines(engines, voiceEngine());
    engines.hidden = !catalog.voice?.onMac;
    engines.disabled = state !== "listening";
    engines.options[0].disabled = !catalog.voice?.hasKey;  // a key is added in the settings
    $("voice-dot").dataset.state = state;
    $("voice-time").textContent = "";
    $("voice-done").hidden = state !== "listening";
  }

  function voiceWork() {
    const { onMac } = catalog.voice || {};
    return voiceEngine() === "local" && onMac.state === "downloading" ? t("voiceDownloading", { p: onMac.progress }) : t("voiceWorking");
  }

  function cancelDictation() {
    if (!dictatingTo) return;
    recording?.cancel();
    voiceWaiting = null;
    showVoiceBar(null);
  }

  /// On first use, a page without a microphone or no key yet: the settings say what is missing.
  function dictate() {
    if (dictatingTo) return recording ? recording.stop() : undefined;
    if (!current || !isRunning(current)) return;
    if (!canRecord()) return openVoice();
    const missing = engineProblem(voiceEngine());
    if (missing) return openVoice(missing);
    const target = dictatingTo = current;
    activePane().parts.stopped.before($("voice-bar"));  // in the window it is for
    showVoiceBar("listening");
    $("voice-done").focus();
    record((s) => { $("voice-time").textContent = clock(s); }, (blob, problem) => {
      if (!blob) { showVoiceBar(null); return showError(problem); }
      showVoiceBar("working");
      transcribe(blob, voiceEngine(), (msg) => {
        showVoiceBar(null);
        if (msg.noKey || msg.noModel) return openVoice(msg.error);
        if (msg.error) return showError(msg.error);
        typeDictated(msg.text, target);
      });
    });
  }

  /// Never into a permission dialog (a "1" would answer it), a paused session (its input is dropped) or
  /// another session than the one it was said to: there the text waits in the paste dialog.
  function typeDictated(text, target) {
    const s = live.get(target), pane = paneOf(target);
    if (pane?.attached === target && s?.running && !s.permission && s.status !== "paused") {
      pane.term.paste(text + " ");  // so that the next one can follow
      if (pane === activePane()) focusTerminal();
    } else {
      openPaste(text);
    }
  }

  $("voice-done").onclick = () => recording?.stop();
  $("voice-cancel").onclick = () => { cancelDictation(); focusTerminal(); };
  $("voice-bar").onkeydown = (ev) => { if (ev.key === "Escape") { cancelDictation(); focusTerminal(); } };

  // Settings and test.

  function openVoice(problem) {
    cancelDictation();
    $("voice-key").value = "";
    $("voice-result").hidden = true;
    voiceProblem(problem);
    const mic = canRecord();
    $("voice-insecure").hidden = mic;
    $("voice-insecure").textContent = window.isSecureContext ? t("voiceNoRecorder")
      : t("voiceInsecure", { url: `http://localhost:${location.port || 80}` });
    $("voice-test-row").hidden = !mic;
    showVoiceTest(null);
    fillEngines($("voice-engine"), voiceEngine());
    fillModels([], catalog.voice?.model);
    showEngine();
    $("voice-dialog").showModal();
    command({ type: "voice" });
  }

  function voiceProblem(text) {
    $("voice-error").textContent = text || "";
    $("voice-error").hidden = !text;
  }

  /// The fields of the engine picked in the dialog, and only those.
  function showEngine() {
    const onMac = $("voice-engine").value === "local";
    $("voice-engine-row").hidden = !catalog.voice?.onMac;
    $("voice-help").textContent = t(onMac ? "voiceHelpLocal" : "voiceHelp");
    $("voice-key-row").hidden = $("voice-model-row").hidden = onMac;
    $("voice-plain").hidden = onMac || window.isSecureContext;
    $("voice-onmac").hidden = !onMac;
    const option = (value, label) => Object.assign(el("option", null, label), { value });
    const names = new Intl.DisplayNames([lang], { type: "language" });
    const codes = onMac ? catalog.voice.onMac.languages : voiceLanguages;
    $("voice-language").replaceChildren(...(onMac ? [] : [option("", t("voiceAuto"))]), ...codes.map((l) => option(l, names.of(l))));
    $("voice-language").value = onMac ? localLanguage() : catalog.voice?.language || "";
    showVoiceSaved();
  }

  /// What the Mac has: the key, and the TinyASR model.
  function showVoiceSaved() {
    const { hasKey, onMac } = catalog.voice || {};
    $("voice-key").placeholder = hasKey ? t("voiceKeySaved") : "sk-or-…";
    $("voice-forget").hidden = !hasKey || $("voice-engine").value === "local";
    fillEngines($("voice-engine"));
    $("voice-download").hidden = !["missing", "failed"].includes(onMac?.state);
    $("voice-onmac-state").textContent = onMac?.state === "downloading" ? t("voiceDownloading", { p: onMac.progress })
      : onMac?.state === "ready" ? t("voiceReady") : onMac?.state === "failed" ? `${t("voiceDownloadFailed")}: ${onMac.error}` : "";
  }

  $("voice-engine").onchange = () => { voiceProblem(); $("voice-result").hidden = true; showEngine(); };
  $("voice-download").onclick = () => { voiceProblem(); command({ type: "voiceDownload" }); };

  function fillModels(models, chosen) {
    const list = chosen && !models.some((m) => m.id === chosen) ? [{ id: chosen, name: chosen }, ...models] : models;
    $("voice-model").replaceChildren(...list.map((m) => Object.assign(el("option", null, m.name), { value: m.id })));
    if (chosen) $("voice-model").value = chosen;
  }

  /// Returns what is still missing to use it, or null.
  function saveVoice() {
    const engine = $("voice-engine").value, language = $("voice-language").value;
    const key = engine === "local" ? "" : $("voice-key").value.trim();
    const changes = engine === "local" ? { engine, localLanguage: language } : { engine, model: $("voice-model").value, language };
    // Without a key typed the saved one stays.
    command({ type: "voiceSet", ...changes, ...(key ? { key } : {}) });
    Object.assign(catalog.voice ||= {}, changes, key ? { hasKey: true } : {});
    $("voice-key").value = "";
    return engineProblem(engine);
  }

  function onVoice(msg) {
    const { type, saved, error, models, modelsError, ...voice } = msg;
    catalog.voice = voice;
    if (dictatingTo) {
      fillEngines($("voice-bar-engine"));
      if (!recording) $("voice-state").textContent = voiceWork();
    }
    if (!$("voice-dialog").open) { if (error) showError(error); return; }
    showVoiceSaved();
    // The list arrives after the dialog opened: a choice already made stays.
    if (models) fillModels(models, $("voice-model").value);
    const problem = error || ($("voice-engine").value !== "local" && modelsError);
    if (problem) voiceProblem(problem);
  }

  function showVoiceTest(state) {
    $("voice-test").textContent = t(state === "listening" ? "voiceTestStop" : "voiceTest");
    $("voice-test").disabled = state === "working";
    $("voice-test-state").textContent = state ? t(state === "listening" ? "voiceListening" : "voiceWorking") : "";
  }

  /// Tests what the dialog shows, so it is saved first. The text stays in the dialog.
  $("voice-test").onclick = () => {
    if (recording) return recording.stop();
    voiceProblem();
    $("voice-result").hidden = true;
    const missing = saveVoice();
    if (missing) return voiceProblem(missing);
    showVoiceTest("listening");
    record((s) => { $("voice-test-state").textContent = `${t("voiceListening")} ${clock(s)}`; }, (blob, problem) => {
      if (!blob) { showVoiceTest(null); return voiceProblem(problem); }
      showVoiceTest("working");
      transcribe(blob, voiceEngine(), (msg) => {
        showVoiceTest(null);
        if (msg.error) return voiceProblem(msg.error);
        $("voice-result").textContent = msg.text;
        $("voice-result").hidden = false;
        const facts = [t("voiceTestTook", { took: nf(1).format(msg.took) })];
        if (msg.cost != null) facts.push(t("voiceCost", { cost: new Intl.NumberFormat(lang, { maximumSignificantDigits: 2 }).format(msg.cost) }));
        $("voice-test-state").textContent = facts.join(" · ");
      });
    });
  };
  $("voice-forget").onclick = () => {
    if (confirm(t("confirmVoiceForget"))) command({ type: "voiceSet", key: "" });
  };
  $("voice-close").onclick = () => $("voice-dialog").close();
  // Ends a test. The event comes a moment after closing: a dictation may have started by then.
  $("voice-dialog").onclose = () => {
    if (dictatingTo) return;
    recording?.cancel();
    voiceWaiting = null;
  };
  $("voice-form").onsubmit = (ev) => {
    ev.preventDefault();
    saveVoice();
    $("voice-dialog").close();
  };

  // MARK: Resources

  let usage = new Map();   // id → { memory, cpu, processes }
  let hostUsage = null;
  const lastCPU = new Map(); // id or "host" → { time (ns), at (ms) }
  let statsTimer = null;

  const resourcesOpen = () => !$("resources").hidden;
  const nf = (digits) => new Intl.NumberFormat(lang, { minimumFractionDigits: digits, maximumFractionDigits: digits });
  function fmtMemory(bytes) {
    const mb = bytes / 1048576;
    return mb >= 1024 ? `${nf(1).format(mb / 1024)} GB` : `${nf(0).format(mb)} MB`;
  }
  const fmtCPU = (cpu) => (cpu == null ? "–" : `${Math.round(cpu)} %`);

  /// CPU % from the change in CPU time between two samples, like ResourceMonitor in the app.
  function sample(key, u, now) {
    const prev = lastCPU.get(key);
    let cpu = null;
    if (prev && now - prev.at > 100) cpu = Math.max(0, u.cpuTime - prev.time) / 1e6 / (now - prev.at) * 100;
    lastCPU.set(key, { time: u.cpuTime, at: now });
    return { memory: u.memory, cpu, processes: u.processes };
  }

  /// Samples only while the page is visible: every 10 s for the footer, every 2 s with the panel open.
  function pollStats() {
    clearTimeout(statsTimer);
    if (!isOpen() || document.visibilityState !== "visible") return;
    send({ type: "stats" }, (r) => {
      if (r.error) return;
      const now = performance.now();
      const next = new Map();
      const seen = new Set(["host"]);
      for (const e of r.usage || []) { next.set(e.id, sample(e.id, e.usage, now)); seen.add(e.id); }
      for (const k of lastCPU.keys()) if (!seen.has(k)) lastCPU.delete(k);
      usage = next;
      hostUsage = r.hostUsage ? sample("host", r.hostUsage, now) : null;
      renderUsage();
    });
    statsTimer = setTimeout(pollStats, resourcesOpen() ? 2000 : 10000);
  }

  function totals() {
    let memory = hostUsage?.memory || 0, cpu = hostUsage?.cpu ?? null;
    for (const u of usage.values()) {
      memory += u.memory;
      if (u.cpu != null) cpu = (cpu || 0) + u.cpu;
    }
    return { memory, cpu };
  }

  function renderUsage() {
    if (peeked) fillPeek();
    const running = [...live.values()].filter((s) => s.running);
    const { memory, cpu } = totals();
    const n = running.length;
    $("usage-summary").textContent =
      `${n === 1 ? t("oneSession") : t("nSessions", { n })} · ${fmtMemory(memory)} · CPU ${fmtCPU(cpu)}`;
    if (!resourcesOpen()) return;

    const paused = running.filter((s) => s.status === "paused").length;
    $("resources-count").textContent = t("runningPaused", { r: n, p: paused });
    $("total-mem").textContent = fmtMemory(memory);
    $("total-cpu").textContent = fmtCPU(cpu);

    const rows = $("usage-rows");
    rows.replaceChildren();
    if (!n) rows.append(el("p", "none", t("noRunning")));
    running.sort((a, b) => (usage.get(b.id)?.memory || 0) - (usage.get(a.id)?.memory || 0));
    for (const s of running) {
      const v = view(s.id);
      const u = usage.get(s.id);
      const r = el("div", "usage-row");
      r.dataset.clickable = "";
      r.onclick = () => { toggleResources(false); select(s.id); };
      const dot = el("span", "dot");
      dot.dataset.status = v.status;
      const text = el("span", "row-text");
      text.append(el("span", "row-title", v.title), el("span", "row-sub", projectName(v)));
      const pause = el("button", "icon-btn");
      pause.innerHTML = v.status === "paused" ? playIcon : pauseIcon;
      const label = v.status === "paused" ? t("continue") : t("pause");
      pause.setAttribute("aria-label", `${label}: ${v.title}`);
      pause.title = label;
      pause.onclick = (ev) => { ev.stopPropagation(); togglePause(s.id); };
      const halt = el("button", "icon-btn");
      halt.innerHTML = stopIcon;
      halt.setAttribute("aria-label", `${t("stop")}: ${v.title}`);
      halt.title = t("stop");
      halt.onclick = (ev) => { ev.stopPropagation(); confirmStop(s.id); };
      r.append(dot, text, el("span", "num mem", u ? fmtMemory(u.memory) : "–"), el("span", "num cpu", fmtCPU(u?.cpu)), pause, halt);
      rows.append(r);
    }
    rows.append(el("hr", "usage-sep"));
    const h = el("div", "usage-row");
    const hostText = el("span", "row-text");
    hostText.append(el("span", "row-title", t("host")));
    h.append(el("span"), hostText, el("span", "num mem", hostUsage ? fmtMemory(hostUsage.memory) : "–"),
      el("span", "num cpu", fmtCPU(hostUsage?.cpu)), el("span"), el("span"));
    rows.append(h);

    const idle = running.filter((s) => s.status === "idle");
    const pi = $("pause-idle");
    pi.hidden = !idle.length;
    pi.textContent = t("pauseIdle", { n: idle.length });
    pi.onclick = () => { for (const s of idle) togglePause(s.id); };
  }

  function toggleResources(show = !resourcesOpen()) {
    $("resources").hidden = !show;
    $("usage-btn").setAttribute("aria-expanded", String(show));
    if (show) { closeMenu(); renderUsage(); }
    pollStats();
  }
  $("usage-btn").onclick = (ev) => { ev.stopPropagation(); toggleResources(); };
  $("restart-host").onclick = () => {
    const n = [...live.values()].filter((s) => s.running).length;
    if (!confirm(t("confirmRestartHost", { n }))) return;
    toggleResources(false);
    command({ type: "restartHost", ...gridSize() });
  };

  // MARK: UI

  function setConn(state) {
    const c = $("conn");
    c.dataset.state = state;
    c.title = state === "open" ? "" : t("reconnecting");
  }

  let errorTimer = null;
  /// The empty pane is hidden while a session is open, so errors float over the terminal area
  /// instead: otherwise a failed start would leave no sign of it.
  function showError(text) {
    $("toast-text").textContent = text;
    $("toast").hidden = false;
    clearTimeout(errorTimer);
    errorTimer = setTimeout(hideError, 5000);
  }
  function hideError() {
    clearTimeout(errorTimer);
    errorTimer = null;
    $("toast").hidden = true;
  }
  $("toast-close").onclick = hideError;

  function showLogin(error) {
    paintSpace(null);
    $("app").hidden = true;
    $("login").hidden = false;
    $("login-error").hidden = !error;
    $("login-error").textContent = error || "";
    $("login-machine").hidden = !machines.length;
    $("login-machine").firstElementChild.textContent = machineName(machine);
    const passkey = !!passkeyAsked;
    $("login-help").textContent = t(passkey ? "passkeyAsk" : "loginHelp");
    $("token").hidden = $("login-submit").hidden = passkey;
    $("token").required = !passkey;
    $("login-passkey").hidden = !passkey;
    $(passkey ? "login-passkey" : "token").focus();
  }

  function showApp() {
    $("login").hidden = true;
    $("app").hidden = false;
    $("app").dataset.view = current ? "terminal" : "list";
    shownPanes().forEach(refit);
  }

  $("login-form").onsubmit = (ev) => {
    ev.preventDefault();
    token = $("token").value.trim();
    if (!token) return;
    $("token").value = "";
    dropConnection();
    connect();
  };

  // MARK: Passkeys

  function forgetSignIn() {
    store.set("token", null);
    store.set("device", null);
    token = device = null;
  }

  /// What the list of browsers on the Mac says: "iPhone · Safari".
  function browserName() {
    const ua = navigator.userAgent;
    const has = (pairs) => pairs.find(([re]) => re.test(ua))?.[1];
    const system = navigator.maxTouchPoints > 1 && /Macintosh/.test(ua) ? "iPad"
      : has([[/iPhone/, "iPhone"], [/iPad/, "iPad"], [/Android/, "Android"], [/Macintosh/, "Mac"], [/Windows/, "Windows"], [/Linux/, "Linux"]]);
    const browser = has([[/Edg/, "Edge"], [/Firefox|FxiOS/, "Firefox"], [/Chrome|CriOS/, "Chrome"], [/Safari/, "Safari"]]);
    return [system, browser].filter(Boolean).join(" · ") || "?";
  }

  const toBytes = (s) => Uint8Array.from(atob(s.replace(/-/g, "+").replace(/_/g, "/")), (c) => c.charCodeAt(0));
  const fromBytes = (b) => btoa(String.fromCharCode(...new Uint8Array(b))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
  const passkeyRefs = (ids) => ids.map((id) => ({ type: "public-key", id: toBytes(id) }));
  // IP addresses are secure nowhere but on this computer, and no passkey can belong to one.
  const passkeysWork = () => !!window.PublicKeyCredential && !/^[\d.]+$|:/.test(location.hostname);

  // The machine waits for it: the password was right.
  let passkeyAsked = null;

  async function answerPasskey(quiet) {
    const asked = passkeyAsked;
    if (!asked || asked.busy) return;
    asked.busy = true;
    $("login-error").hidden = true;
    try {
      const found = await navigator.credentials.get({ publicKey: {
        challenge: toBytes(asked.challenge), rpId: asked.rpID, allowCredentials: passkeyRefs(asked.ids), userVerification: "required", timeout: 110000,
      } });
      if (passkeyAsked !== asked) return;
      asked.answered = true;
      command({ type: "assert", id: fromBytes(found.rawId), clientData: fromBytes(found.response.clientDataJSON),
        authData: fromBytes(found.response.authenticatorData), signature: fromBytes(found.response.signature) });
    } catch {
      asked.busy = false;
      if (passkeyAsked === asked && !quiet) showLogin(t("passkeyFailed"));
    }
  }
  $("login-passkey").onclick = () => answerPasskey(false);

  function openSecurity() {
    $("security-body").replaceChildren();
    $("security-error").hidden = true;
    $("security-add").hidden = true;
    $("security-dialog").showModal();
    command({ type: "security" });
  }

  function renderSecurity({ passkeys, error }) {
    const works = passkeysWork();
    const body = $("security-body");
    body.replaceChildren();
    for (const p of passkeys) {
      const row = el("div", "passkey-row");
      const when = new Date(p.created * 1000).toLocaleDateString();
      row.append(el("div", null, p.name), el("div", "row-sub", `${p.host}${p.here ? ` (${t("passkeyHere")})` : ""} · ${when}`));
      body.append(row);
    }
    if (!passkeys.length) body.append(el("p", null, t("passkeyNone")));
    $("security-note").textContent = !works ? t("passkeyInsecure") : t(passkeys.length ? "passkeyManage" : "passkeyFirst");
    $("security-error").hidden = !error;
    $("security-error").textContent = error ? t("passkeyNotAdded") : "";
    $("security-add").hidden = !works;
    $("security-add").disabled = false;
  }

  async function createPasskey({ challenge, rpID, exclude }) {
    try {
      const made = await navigator.credentials.create({ publicKey: {
        challenge: toBytes(challenge), rp: { id: rpID, name: "Terminaly" },
        // One for each machine: a manager shows them side by side.
        user: { id: crypto.getRandomValues(new Uint8Array(16)), name: machineName(machine), displayName: `Terminaly · ${machineName(machine)}` },
        pubKeyCredParams: [{ type: "public-key", alg: -7 }], excludeCredentials: passkeyRefs(exclude),
        authenticatorSelection: { residentKey: "preferred", userVerification: "required" }, attestation: "none", timeout: 110000,
      } });
      command({ type: "passkeyAdd", name: browserName(), clientData: fromBytes(made.response.clientDataJSON),
        authData: fromBytes(made.response.getAuthenticatorData()) });
    } catch {
      $("security-error").textContent = t("passkeyNotAdded");
      $("security-error").hidden = false;
      $("security-add").disabled = false;
    }
  }
  $("security-add").onclick = () => {
    $("security-add").disabled = true;
    $("security-error").hidden = true;
    command({ type: "passkeyStart" });
  };
  $("security-close").onclick = () => $("security-dialog").close();
  $("help-open").onclick = () => window.TerminalyHelp.open(!!catalog.server);
  $("logout").onclick = () => {
    cancelDictation();
    command({ type: "signOut" });
    forgetSignIn();
    dropConnection();
    showLogin();
  };

  // MARK: Machines

  const machineName = (origin) => (origin === home ? browserStore.get("machineName") : machines.find((m) => m.origin === origin)?.name)
    || new URL(origin).host;
  const saveMachines = () => browserStore.set("machines", machines.length ? JSON.stringify(machines) : null);

  /// The machine just said what it calls itself; a name given when adding it wins.
  function nameMachine() {
    const name = catalog.machine;
    const m = machines.find((m) => m.origin === machine);
    if (name && machine === home) browserStore.set("machineName", name);
    else if (name && m && !m.named) { m.name = name; saveMachines(); }
    showMachine();
  }

  function showMachine() {
    $("machine-name").textContent = machines.length ? machineName(machine) : "Terminaly";
  }

  function dropConnection() {
    clearTimeout(retryTimer);
    clearTimeout(catalogTimer);
    clearTimeout(statsTimer);
    if (ws) { ws.onopen = ws.onmessage = ws.onclose = null; ws.close(); ws = null; }
    pending.clear();
    passkeyAsked = null;
    for (const pane of panes) pane.attached = null;
  }

  /// Leaves nothing of the machine that was shown: what is on screen must be what gets the keys.
  function switchMachine(origin) {
    cancelDictation();
    recording?.cancel();
    voiceWaiting = null;
    for (const d of document.querySelectorAll("dialog[open]")) d.close();
    closeMenu();
    hideError();
    toggleResources(false);
    dropConnection();

    machine = origin;
    browserStore.set("machine", origin === home ? null : origin);
    token = store.get("token");
    device = token ? null : store.get("device");
    workspace = store.get("workspace") || "";
    projectOrder = storedList("projectOrder");
    collapsed.clear();
    for (const k of storedList("collapsed")) collapsed.add(k);

    loaded = unreachable = false;
    current = null;
    retryDelay = 1000;
    live.clear();
    catalog = { workspaces: [], projects: [], presets: [], sessions: [] };
    restartAfterExit.clear();
    startedWithParent.clear();
    mcpMenu = null;
    crons = []; cronsOld = false; cronsFor = null; cronError = null;
    ideas = []; ideasOld = false; ideasFor = null; ideaError = null; ideasStale = false;
    ideaDrafts.clear();
    ideaWhole.clear();
    sandboxesFor = null;
    usage = new Map();
    hostUsage = null;
    lastCPU.clear();
    $("usage-summary").textContent = "";
    slots = Array(maxPanes).fill(null);
    active = 0;
    zoomedFrom = null;
    for (const pane of panes) {
      if (pane.opened) pane.term.reset();
      setForeign(pane, false);
      pane.parts.card.hidden = true;
      pane.parts.empty.hidden = false;
    }
    showMachine();
    if (!canSignIn()) return showLogin();
    showApp();
    render();
    connect();
  }

  function openMachineMenu(at) {
    const items = [home, ...machines.map((m) => m.origin)].map((origin) => {
      const { host } = new URL(origin);
      return {
        label: machineName(origin), detail: machineName(origin) === host ? null : host, checked: origin === machine,
        run: () => { if (origin !== machine) switchMachine(origin); },
      };
    });
    items.push("-", { label: t("addMachine"), run: openAddMachine });
    if (loaded && catalog.passkeys) items.push({ label: `${t("passkeys")}…`, run: openSecurity });
    if (machine !== home) items.push({ label: t("removeMachine", { name: machineName(machine) }), danger: true, run: removeMachine });
    showMenu("machine", t("machine"), items, at);
  }

  function removeMachine() {
    const origin = machine;
    if (!confirm(t("confirmRemoveMachine", { name: machineName(origin) }))) return;
    command({ type: "signOut" });
    machines = machines.filter((m) => m.origin !== origin);
    saveMachines();
    switchMachine(home);
    for (const k of ["token", "device", "session", "windows", "workspace", "projectOrder", "collapsed"]) browserStore.set(machineKey(origin, k), null);
  }

  function openAddMachine() {
    $("machine-form").reset();
    $("machine-error").hidden = true;
    $("machine-here").textContent = home;
    $("machine-dialog").showModal();
    $("machine-link").focus();
  }

  /// A pasted link carries the token after "#"; an address alone may come without scheme or port.
  function parseMachine(text) {
    const bare = !/^[a-z]+:\/\//i.test(text);
    let url;
    try { url = new URL(bare ? `${location.protocol}//${text}` : text); } catch { return null; }
    if (!/^https?:$/.test(url.protocol) || !url.hostname) return null;
    if (bare && !url.port && url.protocol === "http:") url.port = "7878";
    return { origin: url.origin, token: new URLSearchParams(url.hash.slice(1)).get("token") };
  }

  $("machine-form").onsubmit = (ev) => {
    ev.preventDefault();
    const fail = (key) => { $("machine-error").textContent = t(key); $("machine-error").hidden = false; };
    const found = parseMachine($("machine-link").value.trim());
    if (!found) return fail("machineBadLink");
    if (location.protocol === "https:" && found.origin.startsWith("http:")) return fail("machineNeedsHTTPS");
    const secret = found.token || $("machine-token").value.trim() || browserStore.get(machineKey(found.origin, "token"));
    if (!secret && !browserStore.get(machineKey(found.origin, "device"))) return fail("machineNoToken");
    const name = $("machine-new-name").value.trim();
    if (found.origin !== home) {
      const old = machines.find((m) => m.origin === found.origin);
      const entry = name ? { origin: found.origin, name, named: true } : old || { origin: found.origin };
      machines = old ? machines.map((m) => (m === old ? entry : m)) : [...machines, entry];
      saveMachines();
    }
    if (secret) browserStore.set(machineKey(found.origin, "token"), secret);
    $("machine-form").reset();
    switchMachine(found.origin);
  };
  $("machine-cancel").onclick = () => { $("machine-form").reset(); $("machine-dialog").close(); };
  for (const id of ["machine", "login-machine"]) {
    $(id).onclick = (ev) => { ev.stopPropagation(); openMachineMenu($(id)); };
  }

  const keys = { esc: "\x1b", tab: "\t", up: "\x1b[A", down: "\x1b[B", ctrlc: "\x03", enter: "\r" };
  for (const b of $("keys").querySelectorAll("button[data-key]")) {
    b.onclick = () => sendInput(encoder.encode(keys[b.dataset.key]));
  }
  // A phone cannot paste into the terminal: xterm's input is a hidden textarea, so the long
  // press never offers Paste, and without HTTPS there is no clipboard API to read from.
  function openPaste(text) {
    $("paste-text").value = text;
    $("paste-dialog").showModal();
    $("paste-text").focus();
  }
  $("paste-open").onclick = () => openPaste("");
  $("paste-cancel").onclick = () => $("paste-dialog").close();
  $("paste-form").onsubmit = (ev) => {
    ev.preventDefault();
    const text = $("paste-text").value;
    $("paste-dialog").close();
    if (text && activePane().attached) activePane().term.paste(text);  // bracketed when the program asked for it
  };
  // Back from a hidden tab: the socket may have died while the phone slept.
  document.addEventListener("visibilitychange", () => {
    if (document.visibilityState !== "visible") return;
    if (canSignIn() && !ws) connect();
    else pollStats();
  });

  showMachine();
  if (canSignIn()) connect();
  else showLogin();
})();
