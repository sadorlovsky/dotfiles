"use strict";
// Tinycast menu-bar command: renders ~/.cache/dotfiles-status/state.json.
// Hand-written CommonJS (no JSX, no build step) — see package.json.
// All checking lives in ~/.local/bin/dotfiles-status; this file only displays.

const React = require("react");
const { MenuBarExtra, Icon, Color, open } = require("@raycast/api");
const fs = require("fs");
const os = require("os");
const path = require("path");
const { execFile } = require("child_process");

const h = React.createElement;
const HOME = os.homedir();
const STATE = path.join(HOME, ".cache/dotfiles-status/state.json");
const TOOL = path.join(HOME, ".local/bin/dotfiles-status");
const STALE_MS = 60 * 60 * 1000; // the agent runs every 15 minutes
const MAX_ROWS = 15;

function readState() {
  try {
    return JSON.parse(fs.readFileSync(STATE, "utf8"));
  } catch (error) {
    return null;
  }
}

function tool(...args) {
  return new Promise((resolve) => execFile(TOOL, args, { timeout: 120000 }, () => resolve()));
}

const inTerminal = (command) => tool("term", command);

function ago(iso) {
  const minutes = Math.round((Date.now() - Date.parse(iso)) / 60000);
  if (!Number.isFinite(minutes)) return "never";
  if (minutes < 1) return "just now";
  if (minutes < 60) return `${minutes} min ago`;
  const hours = Math.round(minutes / 60);
  return hours < 48 ? `${hours} h ago` : `${Math.round(hours / 24)} d ago`;
}

const plural = (n, word) => `${n} ${word}${n === 1 ? "" : "s"}`;

// Menu-bar face per status: icon, tint, short title.
function face(state, stale) {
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
      return { icon: Icon.ArrowUpCircle, tint: Color.Blue, title: "", tooltip: "Local changes not pushed" };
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

function describeStatus(line) {
  const editedHere = line[0] === "M" || line[0] === "D";
  switch (line[1]) {
    case "R":
      return "script will run";
    case "A":
      return "will be created";
    case "D":
      return "will be deleted";
    case "M":
      return editedHere ? "edited here, apply overwrites it" : "will be updated";
    default:
      return editedHere ? "edited here" : "changed";
  }
}

// A status line as a menu row: the path as title, what it means as subtitle.
function statusRow(line, extra) {
  return h(MenuBarExtra.Item, { key: line, title: statusPath(line), subtitle: describeStatus(line), ...extra });
}

function Command() {
  const state = readState();
  const stale = state ? Date.now() - Date.parse(state.checked_at) > STALE_MS : false;
  const f = face(state, stale);
  const icon = f.tint ? { source: f.icon, tintColor: f.tint } : f.icon;
  const sections = [];

  if (state) {
    sections.push(
      h(MenuBarExtra.Section, { key: "head", title: `${state.profile} · checked ${ago(state.checked_at)}` },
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
              onAction: state.repo_url ? () => open(`${state.repo_url}/commit/${c.sha}`) : undefined,
            }),
          ),
          state.incoming.length > 0
            ? h(MenuBarExtra.Submenu, { key: "incoming", title: `Update changes ${plural(state.incoming.length, "target")}`, icon: Icon.Document },
                ...rows(state.incoming, (line) => statusRow(line)))
            : null,
        ),
      );
    }

    if (state.drift.length > 0) {
      sections.push(
        h(MenuBarExtra.Section, { key: "drift", title: `Drift · ${plural(state.drift.length, "target")}` },
          ...rows(state.drift, (line) =>
            statusRow(line, {
              tooltip: "Open chezmoi diff for this target",
              // A script's "path" is just its name, not a target chezmoi diff accepts.
              onAction: () =>
                inTerminal(line[1] === "R" ? "chezmoi diff" : `chezmoi diff ~/'${statusPath(line).replace(/'/g, "'\\''")}'`),
            }),
          ),
        ),
      );
    }

    if (state.packages_missing.length > 0) {
      const where = state.shared_brew ? " (install from the Homebrew owner's account)" : "";
      sections.push(
        h(MenuBarExtra.Section, { key: "packages", title: `Brewfile · ${state.packages_missing.length} missing${where}` },
          ...rows(state.packages_missing, (p) => h(MenuBarExtra.Item, { key: p, title: p, icon: Icon.Box })),
        ),
      );
    }

    if (state.ahead > 0 || state.dirty > 0) {
      const parts = [];
      if (state.ahead > 0) parts.push(`${plural(state.ahead, "commit")} unpushed`);
      if (state.dirty > 0) parts.push(`${plural(state.dirty, "file")} uncommitted`);
      sections.push(
        h(MenuBarExtra.Section, { key: "local", title: "Source repo" },
          h(MenuBarExtra.Item, {
            title: parts.join(", "),
            icon: Icon.ArrowUpCircle,
            tooltip: "The other account won't see these until they're pushed",
            onAction: () => inTerminal("chezmoi git -- status"),
          }),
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
        onAction: () => inTerminal("dotfiles-status update"),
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
        onAction: () => tool("check"),
      }),
    ),
  );

  return h(MenuBarExtra, { icon, title: f.title, tooltip: f.tooltip }, ...sections);
}

module.exports = { default: Command };
