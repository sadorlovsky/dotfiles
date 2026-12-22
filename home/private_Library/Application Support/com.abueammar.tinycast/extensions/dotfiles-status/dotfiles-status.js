"use strict";
// Tinycast menu-bar command: renders ~/.cache/dotfiles-status/state.json and
// action.json, and turns rows into buttons.
// Hand-written CommonJS (no JSX, no build step) — see package.json.
// All logic lives in ~/.local/bin/dotfiles-status; this file only displays
// and calls it. Actions go through `dotfiles-status bg …`, which detaches,
// so a slow `chezmoi update` never blocks or times out the menu.

const React = require("react");
const { MenuBarExtra, Icon, Color, open } = require("@raycast/api");
const fs = require("fs");
const os = require("os");
const path = require("path");
const { execFile } = require("child_process");

const h = React.createElement;
const HOME = os.homedir();
const CACHE = path.join(HOME, ".cache/dotfiles-status");
const TOOL = path.join(HOME, ".local/bin/dotfiles-status");
const STALE_MS = 60 * 60 * 1000; // the agent runs every 15 minutes
const RECENT_MS = 10 * 60 * 1000; // how long a finished action stays listed
const MAX_ROWS = 15;

function readJSON(name) {
  try {
    return JSON.parse(fs.readFileSync(path.join(CACHE, name), "utf8"));
  } catch (error) {
    return null;
  }
}

function tool(...args) {
  return new Promise((resolve) => execFile(TOOL, args, { timeout: 120000 }, () => resolve()));
}

const background = (...args) => tool("bg", ...args);
const inTerminal = (command) => tool("term", command);
const shellQuote = (s) => `'${s.replace(/'/g, "'\\''")}'`;

function ago(iso) {
  const minutes = Math.round((Date.now() - Date.parse(iso)) / 60000);
  if (!Number.isFinite(minutes)) return "never";
  if (minutes < 1) return "just now";
  if (minutes < 60) return `${minutes} min ago`;
  const hours = Math.round(minutes / 60);
  return hours < 48 ? `${hours} h ago` : `${Math.round(hours / 24)} d ago`;
}

const plural = (n, word) => `${n} ${word}${n === 1 ? "" : "s"}`;
// Menus are as wide as their longest row; keep subtitles from stretching it.
const short = (s, max = 70) => (s && s.length > max ? `${s.slice(0, max - 1)}…` : s || "");

// Menu-bar face per status: icon, tint, short title.
function face(state, stale, action) {
  if (action && action.state === "running") {
    return { icon: Icon.CircleProgress50, title: "", tooltip: `${action.name}…` };
  }
  if (!state) return { icon: Icon.QuestionMarkCircle, title: "", tooltip: "dotfiles-status has not run yet" };
  if (stale) return { icon: Icon.Clock, tint: Color.SecondaryText, title: "", tooltip: `Last check ${ago(state.checked_at)}` };
  switch (state.status) {
    case "error":
      return { icon: Icon.XMarkCircle, tint: Color.Red, title: "", tooltip: state.error };
    case "update":
      return { icon: Icon.ArrowDownCircle, tint: Color.Orange, title: String(state.behind), tooltip: `${plural(state.behind, "commit")} to pull` };
    case "drift":
      return { icon: Icon.Warning, tint: Color.Yellow, title: String(state.drift.length), tooltip: "chezmoi status is not clean" };
    case "packages":
      return { icon: Icon.Box, tint: Color.Yellow, title: String(state.packages_missing.length), tooltip: "Brewfile packages missing" };
    case "local":
      return { icon: Icon.ArrowUpCircle, tint: Color.Blue, title: "", tooltip: "Source repo has changes not pushed" };
    default:
      return { icon: Icon.CheckCircle, title: "", tooltip: "Dotfiles up to date" };
  }
}

function rows(items, render) {
  const shown = items.slice(0, MAX_ROWS).map(render);
  if (items.length > MAX_ROWS) {
    shown.push(h(MenuBarExtra.Item, { key: "more", title: `… ${items.length - MAX_ROWS} more` }));
  }
  return shown;
}

// A `chezmoi status` line is "XY path". X: what changed in $HOME since chezmoi
// last wrote it; Y: what apply would do now. Codes: A added, D deleted,
// M modified, R script run.
const statusPath = (line) => line.slice(3);
const editedHere = (line) => line[0] === "M" || line[0] === "D";

function describeStatus(line) {
  switch (line[1]) {
    case "R":
      return "script will run";
    case "A":
      return "will be created";
    case "D":
      return "will be deleted";
    case "M":
      return editedHere(line) ? "edited here, apply overwrites it" : "will be updated";
    default:
      return editedHere(line) ? "edited here" : "changed";
  }
}

function statusIcon(line) {
  if (line[1] === "R") return Icon.Terminal;
  if (editedHere(line)) return Icon.Pencil;
  if (line[1] === "D") return Icon.Trash;
  return Icon.ArrowDownCircle;
}

// A status line as a plain row: the path as title, what it means as subtitle.
function statusRow(line) {
  return h(MenuBarExtra.Item, { key: line, title: statusPath(line), subtitle: describeStatus(line), icon: statusIcon(line) });
}

// A drift line as a submenu of what can be done about it.
function driftRow(line, readdable) {
  const target = statusPath(line);
  const items = [h(MenuBarExtra.Item, { key: "what", title: describeStatus(line) })];
  if (line[1] === "R") {
    items.push(
      h(MenuBarExtra.Item, { key: "run", title: "Run Pending Scripts", icon: Icon.Play, onAction: () => background("run-scripts") }),
    );
  } else {
    items.push(
      h(MenuBarExtra.Item, {
        key: "repo",
        title: "Use Repo Version",
        subtitle: editedHere(line) ? "overwrites your edit" : "",
        icon: Icon.ArrowDownCircle,
        onAction: () => background("use-repo", target),
      }),
    );
    if (readdable.includes(target)) {
      items.push(
        h(MenuBarExtra.Item, {
          key: "mine",
          title: "Keep My Version",
          subtitle: "copies it into the repo",
          icon: Icon.ArrowUpCircle,
          onAction: () => background("keep-mine", target),
        }),
      );
    }
  }
  items.push(
    h(MenuBarExtra.Item, {
      key: "diff",
      title: "Show Diff",
      icon: Icon.Document,
      onAction: () => inTerminal(line[1] === "R" ? "chezmoi diff" : `chezmoi diff ~/${shellQuote(target)}`),
    }),
  );
  return h(MenuBarExtra.Submenu, { key: line, title: target, icon: statusIcon(line) }, ...items);
}

// The last action, while it runs or for a while after it finished.
function actionRows(action) {
  if (!action) return [];
  const age = Date.now() - Date.parse(action.at);
  if (action.state === "running") {
    return [h(MenuBarExtra.Item, { key: "action", title: `${action.name}…`, subtitle: `started ${ago(action.at)}`, icon: Icon.CircleProgress50 })];
  }
  // Background actions can't reach 1Password; that one step stays listed
  // until it's done, however long ago the update ran.
  if (action.state === "needs-terminal") {
    return [
      h(MenuBarExtra.Item, {
        key: "action",
        title: "Apply Secrets in Terminal",
        subtitle: `${action.name} left a 1Password template`,
        tooltip: action.message,
        icon: { source: Icon.Warning, tintColor: Color.Orange },
        onAction: () => inTerminal("chezmoi apply -v && dotfiles-status check --no-fetch"),
      }),
    ];
  }
  if (age > RECENT_MS) return [];
  if (action.state === "failed") {
    return [
      h(MenuBarExtra.Item, {
        key: "action",
        title: `${action.name} failed`,
        subtitle: short(action.message),
        tooltip: `${action.message}\n\nClick to open the action log.`,
        icon: { source: Icon.XMarkCircle, tintColor: Color.Red },
        onAction: () => open(action.log),
      }),
    ];
  }
  return [h(MenuBarExtra.Item, { key: "action", title: `${action.name}: done`, subtitle: ago(action.at), icon: Icon.CheckCircle })];
}

function Command() {
  const state = readJSON("state.json");
  const action = readJSON("action.json");
  const stale = state ? Date.now() - Date.parse(state.checked_at) > STALE_MS : false;
  const busy = action && action.state === "running";
  const f = face(state, stale, action);
  const icon = f.tint ? { source: f.icon, tintColor: f.tint } : f.icon;
  const sections = [];

  if (state) {
    sections.push(
      h(MenuBarExtra.Section, { key: "head", title: `${state.profile} · checked ${ago(state.checked_at)}` },
        ...actionRows(action),
        state.error ? h(MenuBarExtra.Item, { title: state.error, icon: Icon.XMarkCircle }) : null,
        state.warning ? h(MenuBarExtra.Item, { title: state.warning, icon: Icon.Warning }) : null,
        state.status === "ok" ? h(MenuBarExtra.Item, { title: "Up to date", icon: Icon.CheckCircle }) : null,
        state.status === "behind"
          ? h(MenuBarExtra.Item, { title: `${plural(state.behind, "commit")} upstream, none for this profile`, icon: Icon.CheckCircle })
          : null,
      ),
    );

    if (state.commits.length > 0) {
      sections.push(
        h(MenuBarExtra.Section, { key: "commits", title: `Incoming · ${plural(state.behind, "commit")}` },
          ...rows(state.commits, (c) =>
            h(MenuBarExtra.Item, {
              key: c.sha,
              title: c.subject,
              subtitle: c.sha,
              tooltip: "Open the commit on GitHub",
              onAction: state.repo_url ? () => open(`${state.repo_url}/commit/${c.sha}`) : undefined,
            }),
          ),
          state.incoming.length > 0
            ? h(MenuBarExtra.Submenu, { key: "incoming", title: `Update changes ${plural(state.incoming.length, "target")}`, icon: Icon.Document },
                ...rows(state.incoming, statusRow))
            : null,
        ),
      );
    }

    if (state.drift.length > 0) {
      const readdable = state.readdable || [];
      sections.push(
        h(MenuBarExtra.Section, { key: "drift", title: `Drift · ${plural(state.drift.length, "target")}` },
          ...rows(state.drift, (line) => driftRow(line, readdable)),
        ),
      );
    }

    if (state.packages_missing.length > 0) {
      const where = state.shared_brew ? " (install from the Homebrew owner's account)" : "";
      sections.push(
        h(MenuBarExtra.Section, { key: "packages", title: `Brewfile · ${state.packages_missing.length} missing${where}` },
          ...rows(state.packages_missing, (p) => h(MenuBarExtra.Item, { key: p, title: p, icon: Icon.Box })),
          state.shared_brew
            ? null
            : h(MenuBarExtra.Item, { key: "install", title: "Install Missing", icon: Icon.Download, onAction: busy ? undefined : () => background("install-packages") }),
        ),
      );
    }

    const changes = state.changes || [];
    if (state.ahead > 0 || changes.length > 0) {
      const parts = [];
      if (changes.length > 0) parts.push(`${plural(changes.length, "change")} uncommitted`);
      if (state.ahead > 0) parts.push(`${plural(state.ahead, "commit")} unpushed`);
      sections.push(
        h(MenuBarExtra.Section, { key: "local", title: `Source repo · ${parts.join(", ")}` },
          ...rows(changes, (line) =>
            h(MenuBarExtra.Item, {
              key: line,
              title: line.slice(3),
              subtitle: line.startsWith("??") ? "new" : line.slice(0, 2).includes("D") ? "deleted" : "modified",
              icon: Icon.Pencil,
            }),
          ),
          changes.length > 0
            ? h(MenuBarExtra.Item, {
                key: "commit",
                title: "Commit & Push…",
                tooltip: "Asks for a message, commits everything, pushes",
                icon: Icon.Upload,
                onAction: busy ? undefined : () => background("commit"),
              })
            : h(MenuBarExtra.Item, {
                key: "push",
                title: `Push ${plural(state.ahead, "commit")}`,
                icon: Icon.Upload,
                onAction: busy ? undefined : () => background("push"),
              }),
          changes.length > 0
            ? h(MenuBarExtra.Item, {
                key: "discard",
                title: "Discard Changes…",
                tooltip: "Stashes them (chezmoi git -- stash pop brings them back)",
                icon: Icon.Undo,
                onAction: busy ? undefined : () => background("discard"),
              })
            : null,
        ),
      );
    }
  }

  sections.push(
    h(MenuBarExtra.Section, { key: "actions" },
      h(MenuBarExtra.Item, {
        title: "Update (chezmoi update)",
        icon: Icon.ArrowDownCircle,
        shortcut: { modifiers: ["cmd"], key: "u" },
        onAction: busy ? undefined : () => background("update"),
      }),
      h(MenuBarExtra.Item, {
        title: "Show Diff",
        icon: Icon.Document,
        shortcut: { modifiers: ["cmd"], key: "d" },
        onAction: () => inTerminal("chezmoi diff"),
      }),
      h(MenuBarExtra.Item, {
        title: "Check Now",
        icon: Icon.ArrowClockwise,
        shortcut: { modifiers: ["cmd"], key: "r" },
        onAction: () => background("check"),
      }),
      h(MenuBarExtra.Item, {
        title: "Open Action Log",
        icon: Icon.Terminal,
        shortcut: { modifiers: ["cmd"], key: "l" },
        onAction: () => open(path.join(HOME, "Library/Logs/dotfiles-status-actions.log")),
      }),
    ),
  );

  return h(MenuBarExtra, { icon, title: f.title, tooltip: f.tooltip }, ...sections);
}

module.exports = { default: Command };
