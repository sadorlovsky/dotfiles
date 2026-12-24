#!/bin/bash
# <xbar.title>Dotfiles Status</xbar.title>
# <xbar.author.github>sadorlovsky</xbar.author.github>
# <xbar.desc>Is this account's chezmoi-managed $HOME up to date with the remote?</xbar.desc>
# <xbar.dependencies>jq</xbar.dependencies>
# <swiftbar.hideAbout>true</swiftbar.hideAbout>
# <swiftbar.hideRunInTerminal>true</swiftbar.hideRunInTerminal>
# <swiftbar.hideLastUpdated>true</swiftbar.hideLastUpdated>
# <swiftbar.hideDisablePlugin>true</swiftbar.hideDisablePlugin>
#
# SwiftBar plugin: renders ~/.cache/dotfiles-status/state.json and action.json
# and turns rows into buttons. All logic lives in ~/.local/bin/dotfiles-status;
# this only displays and calls it. Buttons run `dotfiles-status bg …`, which
# detaches, so a slow `chezmoi update` never blocks the menu. The script also
# asks SwiftBar to redraw (swiftbar://refreshplugin) whenever it rewrites a
# state file; the 1m in the file name keeps the "checked N min ago" text fresh.
#
# Output format: header line (the menu bar), `---`, then one menu item per
# line as `title | key=value …`; `--` prefixes submenu items. Items without
# bash=/href= are disabled, which is how the info rows and section titles render.
# Never use shortcut=: SwiftBar registers those as global hotkeys.

export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
CACHE="$HOME/.cache/dotfiles-status"
TOOL="$HOME/.local/bin/dotfiles-status"

read_json() { [ -s "$CACHE/$1" ] && jq -c . "$CACHE/$1" 2>/dev/null || echo null; }

jq -nr \
    --argjson state "$(read_json state.json)" \
    --argjson action "$(read_json action.json)" \
    --argjson now "$(date +%s)" \
    --arg tool "$TOOL" \
    --arg log "$HOME/Library/Logs/dotfiles-status-actions.log" '
def STALE: 3600;   # the agent checks every 15 minutes
def RECENT: 600;   # how long a finished action stays listed
def MAX: 15;

def age: $now - ((. // "") | try fromdateiso8601 catch $now);
def ago:
  (age / 60 | floor) as $m
  | if $m < 1 then "just now"
    elif $m < 60 then "\($m) min ago"
    elif $m < 2880 then "\($m / 60 | round) h ago"
    else "\($m / 1440 | round) d ago" end;
def plural($n; $w): "\($n) \($w)\(if $n == 1 then "" else "s" end)";

# Titles: "|" would start the params, a leading "--" would nest the row.
def clean: tostring | gsub("[\r\n]+"; " ") | gsub("\\|"; "¦") | sub("^-+"; "");
# Param values: quoted, and a double quote inside would end them early.
def q: "\"" + (tostring | gsub("[\r\n]+"; " ") | gsub("\""; "\u0027")) + "\"";
# User-provided text: no :emoji: or :sf.symbol: substitution.
def plain: "symbolize=false emojize=false";
# Tint for an sfimage. sfcolor only colors :symbols: inside the title; sfimage
# takes its color from sfconfig (base64 JSON), one color for light and dark.
def sfc($c): "sfconfig=" + ({renderingMode: "Palette", colors: [$c]} | tojson | @base64);

def item($title; $params): ($title | clean) + (if $params == "" then "" else " | " + $params end);
def run($args): "bash=\($tool | q) " + ([$args | to_entries[] | "param\(.key + 1)=\(.value | q)"] | join(" ")) + " terminal=false";
def bg($args): run(["bg"] + $args);
def rows(f): (.[:MAX][] | f), (if length > MAX then "… \(length - MAX) more" else empty end);

def busy: $action != null and $action.state == "running";
def act($params): if busy then "" else $params end;

# The menu-bar face: SF Symbol, tint, count.
def face:
  if busy then {sf: "arrow.triangle.2.circlepath", tip: "\($action.name)…"}
  elif $state == null then {sf: "questionmark.circle", tip: "dotfiles-status has not run yet"}
  elif ($state.checked_at | age) > STALE then {sf: "clock", color: "#8E8E93", tip: "Last check \($state.checked_at | ago)"}
  else {
    error: {sf: "xmark.circle", color: "#FF3B30", tip: $state.error},
    update: {sf: "arrow.down.circle", color: "#FF9500", title: $state.behind, tip: "\(plural($state.behind; "commit")) to pull"},
    drift: {sf: "exclamationmark.triangle", color: "#FFCC00", title: ($state.drift | length), tip: "chezmoi status is not clean"},
    packages: {sf: "shippingbox", color: "#FFCC00", title: ($state.packages_missing | length), tip: "Brewfile packages missing"},
    local: {sf: "arrow.up.circle", color: "#0A84FF", tip: "Source repo has changes not pushed"}
  }[$state.status] // {sf: "checkmark.circle", tip: "Dotfiles up to date"}
  end;

# A `chezmoi status` line is "XY path". X: what changed in $HOME since chezmoi
# last wrote it; Y: what apply would do now. A added, D deleted, M modified,
# R script run.
def target: .[3:];
def edited: .[0:1] == "M" or .[0:1] == "D";
def describe:
  {R: "script will run", A: "will be created", D: "will be deleted"}[.[1:2]]
  // (if .[1:2] == "M" then (if edited then "edited here, apply overwrites it" else "will be updated" end)
      else (if edited then "edited here" else "changed" end) end);
def icon:
  if .[1:2] == "R" then "terminal" elif edited then "pencil" elif .[1:2] == "D" then "trash" else "arrow.down.circle" end;

def status_row($prefix): $prefix + item(target + "  —  " + describe; "sfimage=\(icon) " + plain);

# A drift line as a submenu of what can be done about it.
def drift_row($readdable):
  . as $line | target as $t
  | item($t; "sfimage=\(icon) " + plain),
    "--" + item(describe; ""),
    if .[1:2] == "R" then
      "--" + item("Run Pending Scripts"; act("sfimage=play " + bg(["run-scripts"])))
    else
      "--" + item("Use Repo Version" + (if edited then " (overwrites your edit)" else "" end);
           act("sfimage=arrow.down.circle " + bg(["use-repo", $t]))),
      (if $readdable | index($t) then
         "--" + item("Keep My Version (copies it into the repo)"; act("sfimage=arrow.up.circle " + bg(["keep-mine", $t])))
       else empty end)
    end,
    "--" + item("Show Diff"; "sfimage=doc.text " + run(if $line[1:2] == "R" then ["diff"] else ["diff", $t] end));

# The last action, while it runs or for a while after it finished.
def action_rows:
  if $action == null then empty
  elif $action.state == "running" then
    item("\($action.name)… (started \($action.at | ago))"; "sfimage=arrow.triangle.2.circlepath")
  # Background actions cannot reach 1Password; that step stays listed until
  # it is done, however long ago the update ran.
  elif $action.state == "needs-terminal" then
    item("Apply Secrets in Terminal"; "sfimage=exclamationmark.triangle " + sfc("#FF9500") + " tooltip=\($action.message | q) " + run(["apply-secrets"]))
  elif ($action.at | age) > RECENT then empty
  elif $action.state == "failed" then
    item("\($action.name) failed: \($action.message)";
         "sfimage=xmark.circle " + sfc("#FF3B30") + " length=70 tooltip=\(($action.message + " — click to open the action log") | q) " + plain
         + " bash=/usr/bin/open param1=\($log | q) terminal=false")
  else item("\($action.name): done (\($action.at | ago))"; "sfimage=checkmark.circle")
  end;

def sections:
  if $state == null then empty else
    [ item("\($state.profile) · checked \($state.checked_at | ago)"; ""),
      action_rows,
      (if $state.error != "" then item($state.error; "sfimage=xmark.circle length=70 tooltip=\($state.error | q) " + plain) else empty end),
      (if $state.warning != "" then item($state.warning; "sfimage=exclamationmark.triangle length=70 tooltip=\($state.warning | q) " + plain) else empty end),
      (if $state.status == "ok" then item("Up to date"; "sfimage=checkmark.circle") else empty end),
      (if $state.status == "behind" then item("\(plural($state.behind; "commit")) upstream, none for this profile"; "sfimage=checkmark.circle") else empty end)
    ],

    (if ($state.commits | length) > 0 then
      [ item("Incoming · \(plural($state.behind; "commit"))"; ""),
        ($state.commits | rows(
          item(.subject; "length=70 tooltip=\(("\(.sha) — open on GitHub") | q) " + plain
                         + (if $state.repo_url != "" then " href=\("\($state.repo_url)/commit/\(.sha)" | q)" else "" end)))),
        (if ($state.incoming | length) > 0 then
           item("Update changes \(plural($state.incoming | length; "target"))"; "sfimage=doc.on.doc"),
           ($state.incoming | rows(status_row("--")))
         else empty end)
      ] else empty end),

    (if ($state.drift | length) > 0 then
      [ item("Drift · \(plural($state.drift | length; "target"))"; ""),
        ($state.drift | rows(drift_row($state.readdable // [])))
      ] else empty end),

    (if ($state.packages_missing | length) > 0 then
      [ item("Brewfile · \($state.packages_missing | length) missing"
             + (if $state.shared_brew then " (install from the Homebrew owner’s account)" else "" end); ""),
        ($state.packages_missing | rows(item(.; "sfimage=shippingbox " + plain))),
        (if $state.shared_brew then empty else item("Install Missing"; act("sfimage=arrow.down.to.line " + bg(["install-packages"]))) end)
      ] else empty end),

    (($state.changes // []) as $changes
     | if $state.ahead > 0 or ($changes | length) > 0 then
      [ item("Source repo · " + ([
            (if ($changes | length) > 0 then "\(plural($changes | length; "change")) uncommitted" else empty end),
            (if $state.ahead > 0 then "\(plural($state.ahead; "commit")) unpushed" else empty end)
          ] | join(", ")); ""),
        ($changes | rows(
          item(.[3:] + "  —  " + (if .[0:2] == "??" then "new" elif (.[0:2] | contains("D")) then "deleted" else "modified" end);
               "sfimage=pencil " + plain))),
        (if ($changes | length) > 0 then
           item("Commit & Push…"; act("sfimage=arrow.up.circle tooltip=\("Asks for a message, commits everything, pushes" | q) " + bg(["commit"]))),
           item("Discard Changes…"; act("sfimage=arrow.uturn.backward tooltip=\("Stashes them (chezmoi git -- stash pop brings them back)" | q) " + bg(["discard"])))
         else
           item("Push \(plural($state.ahead; "commit"))"; act("sfimage=arrow.up.circle " + bg(["push"])))
         end)
      ] else empty end)
  end,

  [ item("Update (chezmoi update)"; act("sfimage=arrow.down.circle " + bg(["update"]))),
    item("Show Diff"; "sfimage=doc.text " + run(["diff"])),
    item("Check Now"; "sfimage=arrow.clockwise " + bg(["check"])),
    item("Open Action Log"; "sfimage=list.bullet.rectangle bash=/usr/bin/open param1=\($log | q) terminal=false")
  ];

face as $f
| item(($f.title // "") | tostring;
       "sfimage=\($f.sf)" + (if $f.color then " " + sfc($f.color) else "" end) + " tooltip=\($f.tip | q) dropdown=false"),
  ([sections] | map(join("\n")) | map("---\n" + .) | join("\n"))
'
