#!/bin/bash
# <xbar.title>Dotfiles Status</xbar.title>
# <xbar.author.github>sadorlovsky</xbar.author.github>
# <xbar.desc>Is this account's chezmoi-managed $HOME up to date with the remote?</xbar.desc>
# <xbar.dependencies>jq</xbar.dependencies>
# <swiftbar.hideAbout>true</swiftbar.hideAbout>
# <swiftbar.hideRunInTerminal>true</swiftbar.hideRunInTerminal>
# <swiftbar.hideLastUpdated>true</swiftbar.hideLastUpdated>
# <swiftbar.hideDisablePlugin>true</swiftbar.hideDisablePlugin>
# <swiftbar.hideSwiftBar>true</swiftbar.hideSwiftBar>
#
# SwiftBar plugin: renders ~/.cache/dotfiles-status/state.json and action.json
# and turns rows into buttons. All logic lives in ~/.local/bin/dotfiles-status;
# this only displays and calls it. Buttons run `dotfiles-status bg …`, which
# detaches, so a slow `chezmoi update` never blocks the menu. The script also
# asks SwiftBar to redraw (swiftbar://refreshplugin) whenever it rewrites a
# state file; the 1m in the file name keeps the "checked N min ago" text fresh.
#
# The menu is a to-do list: one row per thing to do, and the row does it. The
# number in the menu bar is how many rows there are. Details and rarely used
# commands go under More. SwiftBar's own items are hidden; Option-click shows
# them.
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
def RECENT: 600;   # how long a failed action stays listed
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
# Rows of a second-level submenu, cut at MAX.
def rows(f): (.[:MAX][] | f), (if length > MAX then "----… \(length - MAX) more" else empty end);

def busy: $action != null and $action.state == "running";
def act($params): if busy then "" else $params end;

# A `chezmoi status` line is "XY path". X: what changed in $HOME since chezmoi
# last wrote it; Y: what apply would do now. A added, D deleted, M modified,
# R script run.
def target: .[3:];
def is_script: .[1:2] == "R";
def edited: (is_script | not) and .[0:1] != " ";
def describe:
  {R: "script will run", A: "will be created", D: "will be deleted"}[.[1:2]] // "will be updated";
def names(f): [.[:MAX][] | f] | join(", ");

# A file changed on this machine: the one case that needs a decision.
def edited_task($readdable):
  target as $t
  | [ item($t + (if .[0:1] == "D" then " was deleted here" else " was edited here" end); "sfimage=pencil " + plain),
      (if $readdable | index($t) then
         "--" + item("Keep My Version"; act("sfimage=arrow.up.circle tooltip=\("Copies this file into the repo" | q) " + bg(["keep-mine", $t])))
       else empty end),
      "--" + item("Use Repo Version"; act("sfimage=arrow.down.circle tooltip=\("Overwrites the change made here" | q) " + bg(["use-repo", $t]))),
      "--" + item("Show Diff"; "sfimage=doc.text " + run(["diff", $t])) ];

# Things to do, each an array of lines: the row, then its submenu if any.
def tasks:
  if $state == null then empty else
    ($state.drift | map(select(is_script))) as $scripts
    | ($state.drift | map(select((is_script or edited) | not))) as $files
    | ($state.changes // []) as $changes
    | (if $action != null and $action.state == "needs-terminal" then
         [item("Apply Secrets in Terminal"; "sfimage=key " + sfc("#FF9500") + " tooltip=\($action.message | q) " + run(["apply-secrets"]))]
       else empty end),
      # `chezmoi update` also applies pending files and runs pending scripts,
      # so those rows only show when there is nothing to pull.
      (if ($state.incoming | length) > 0 then
         [item("Update (\(plural($state.behind; "new commit")))";
               act("sfimage=arrow.down.circle tooltip=\($state.commits | names(.subject) | q) " + bg(["update"])))]
       else
         (if ($files | length) > 0 then
            [item("Apply \(plural($files | length; "File Change"))";
                  act("sfimage=arrow.down.circle tooltip=\($files | names(target) | q) " + bg(["update"])))]
          else empty end),
         (if ($scripts | length) > 0 then
            [item("Run \(plural($scripts | length; "Changed Script"))";
                  act("sfimage=play tooltip=\($scripts | names(target) | q) " + bg(["run-scripts"])))]
          else empty end)
       end),
      ($state.drift[] | select(edited) | edited_task($state.readdable // [])),
      ($state.packages_missing | length as $n | names(.) as $names
       | if $n == 0 then empty
         elif $state.shared_brew then
           [item("\(plural($n; "package")) missing, install from the Homebrew owner’s account"; "sfimage=shippingbox tooltip=\($names | q)")]
         else
           [item("Install \(plural($n; "Missing Package"))"; act("sfimage=shippingbox tooltip=\($names | q) " + bg(["install-packages"])))]
         end),
      (if ($changes | length) > 0 then
         [item("Commit & Push \(plural($changes | length; "Change"))…"; act("sfimage=arrow.up.circle tooltip=\($changes | names(.[3:]) | q) " + bg(["commit"])))]
       elif $state.ahead > 0 then
         [item("Push \(plural($state.ahead; "Commit"))"; act("sfimage=arrow.up.circle " + bg(["push"])))]
       else empty end)
  end;

# The menu-bar face: SF Symbol and tint by status. The count is added below.
def face:
  if busy then {sf: "arrow.triangle.2.circlepath", tip: "\($action.name)…"}
  elif $state == null then {sf: "questionmark.circle", tip: "dotfiles-status has not run yet"}
  elif ($state.checked_at | age) > STALE then {sf: "clock", color: "#8E8E93", tip: "Last check \($state.checked_at | ago)"}
  else {
    error: {sf: "xmark.circle", color: "#FF3B30", tip: $state.error},
    update: {sf: "arrow.down.circle", color: "#FF9500", count: true, tip: "Dotfiles update available"},
    drift: {sf: "exclamationmark.triangle", color: "#FFCC00", count: true, tip: "This Mac differs from the dotfiles repo"},
    packages: {sf: "shippingbox", color: "#FFCC00", count: true, tip: "Brewfile packages missing"},
    local: {sf: "arrow.up.circle", color: "#0A84FF", count: true, tip: "Dotfiles changes not pushed"}
  }[$state.status] // {sf: "checkmark.circle", tip: "Dotfiles up to date"}
  end;

# What is going on, above the to-do rows. Usually nothing.
def notices:
  (if busy then item("\($action.name)…"; "sfimage=arrow.triangle.2.circlepath")
   elif $action != null and $action.state == "failed" and ($action.at | age) <= RECENT then
     item("\($action.name) failed: \($action.message)";
          "sfimage=xmark.circle " + sfc("#FF3B30") + " length=70 tooltip=\(($action.message + " — click to open the action log") | q) " + plain
          + " bash=/usr/bin/open param1=\($log | q) terminal=false")
   else empty end),
  (if $state == null then item("Not checked yet"; "")
   else
     (if $state.error != "" then item($state.error; "sfimage=xmark.circle length=70 tooltip=\($state.error | q) " + plain) else empty end),
     (if $state.warning != "" then item($state.warning; "sfimage=exclamationmark.triangle length=70 tooltip=\($state.warning | q) " + plain) else empty end),
     (if ($state.checked_at | age) > STALE then item("Last checked \($state.checked_at | ago)"; "sfimage=clock") else empty end)
   end);

def more:
  "More",
  (if $state == null then empty else
     "--" + item("\($state.profile) · checked \($state.checked_at | ago)"; "") end),
  "--" + item("Check Now"; "sfimage=arrow.clockwise " + bg(["check"])),
  "--" + item("Run chezmoi update"; act("sfimage=arrow.down.circle " + bg(["update"]))),
  "--" + item("Show Full Diff"; "sfimage=doc.text " + run(["diff"])),
  "--" + item("Open Action Log"; "sfimage=list.bullet.rectangle bash=/usr/bin/open param1=\($log | q) terminal=false"),
  (if $state == null then empty else
     (if ($state.commits | length) > 0 then
        "--" + item("New Commits"; "sfimage=clock.arrow.circlepath"),
        ($state.commits | rows("----" + item(.subject; "length=70 tooltip=\("\(.sha), open on GitHub" | q) " + plain
           + (if $state.repo_url != "" then " href=\("\($state.repo_url)/commit/\(.sha)" | q)" else "" end))))
      else empty end),
     (if ($state.incoming | length) > 0 then
        "--" + item("What Update Changes"; "sfimage=doc.on.doc"),
        ($state.incoming | rows("----" + item(target + "  —  " + describe; plain)))
      else empty end),
     (if (($state.changes // []) | length) > 0 then
        "--" + item("Uncommitted Files"; "sfimage=pencil"),
        ($state.changes | rows("----" + item(.[3:]; plain))),
        "--" + item("Discard Uncommitted Files…"; act("sfimage=arrow.uturn.backward tooltip=\("Stashes them (chezmoi git -- stash pop brings them back)" | q) " + bg(["discard"])))
      else empty end)
   end);

face as $f
| [tasks] as $tasks
| [notices] as $notices
| item(if $f.count and ($tasks | length) > 0 then ($tasks | length | tostring) else "" end;
       "sfimage=\($f.sf)" + (if $f.color then " " + sfc($f.color) else "" end) + " tooltip=\($f.tip | q) dropdown=false"),
  "---",
  $notices[],
  $tasks[:MAX][][],
  (if ($notices + $tasks) == [] then item("Up to date"; "sfimage=checkmark.circle") else empty end),
  "---",
  more
'
