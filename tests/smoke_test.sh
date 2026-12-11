#!/usr/bin/env bash
# End-to-end smoke test with synthetic data in a temporary folder. Never touches config.php or data/.
# Usage: bash tests/smoke_test.sh [care-placement|rainbow-sales]
# Also runs tests/followup_unit_test.php and (when node is installed) tests/followup_presets_test.js.
# Prints the path of a timestamped TXT report, then PASS or FAIL.
set -u   # no pipefail on purpose: "curl | grep -q" gets SIGPIPE when grep exits early and would fail randomly
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PRESET="${1:-care-placement}"
TMP="$(mktemp -d)"
PORT="${SMOKE_PORT:-8765}"
BASE="http://127.0.0.1:$PORT"
TS="$(date +%Y%m%d_%H%M%S)"
REPORT="${SMOKE_REPORT_DIR:-/tmp}/SMOKE_TEST_${PRESET}_$TS.txt"
PASS=0; FAIL=0
J="$TMP/cookies"

log() { echo "$*" >> "$REPORT"; }
ok() { if [ "$1" = 0 ]; then PASS=$((PASS+1)); log "PASS  $2"; else FAIL=$((FAIL+1)); log "FAIL  $2"; fi; }

PW="smoke-test-password-$RANDOM"
HASH="$(php -r 'echo password_hash($argv[1], PASSWORD_DEFAULT);' "$PW")"
TOKEN="test_token_not_real"
cat > "$TMP/config.php" <<PHP
<?php
\$c = require '$ROOT/config.example.php';
\$c['admin_password_hash'] = '$HASH';
\$c['data_dir'] = '$TMP/data';
\$c['pipeline'] = '$PRESET';
\$c['public_base_url'] = '$BASE';
\$c['twilio_auth_token'] = '$TOKEN';
\$c['auto_refresh_seconds'] = 0;
return \$c;
PHP
export CRM_CONFIG="$TMP/config.php"

log "SMOKE TEST $TS  preset=$PRESET"
if git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1; then
  IGN="$(git -C "$ROOT" ls-files --others --ignored --exclude-standard -- src public tools tests deploy docs)"
  [ -z "$IGN" ]; ok $? "no app file is hidden by .gitignore ${IGN:+($IGN)}"
fi
for f in $(cd "$ROOT" && find . -name '*.php' ! -path './.git/*' | sort); do
  php -l "$ROOT/$f" >/dev/null 2>&1; ok $? "php -l $f"
done
php "$ROOT/tools/seed_demo.php" "$PRESET" >/dev/null; ok $? "seed demo data"
php "$ROOT/tests/followup_unit_test.php" > "$TMP/fu_unit.txt" 2>&1; ok $? "follow-ups: unit tests (dates, states, seed dates) pass"
if command -v node >/dev/null 2>&1; then node "$ROOT/tests/followup_presets_test.js" > "$TMP/fu_js.txt" 2>&1; ok $? "follow-ups: JS preset tests (Tomorrow, +3 days, Next Mon, badges) pass"; else log "SKIP  JS preset tests (node not installed)"; fi

php -S 127.0.0.1:$PORT -t "$ROOT/public" >"$TMP/server.log" 2>&1 &
SRV=$!
trap 'kill $SRV ${SRV2:-} 2>/dev/null; rm -rf "$TMP"' EXIT
for i in $(seq 1 30); do curl -s -o /dev/null "$BASE/login.php" && break; sleep 0.2; done

code() { curl -s -o /dev/null -w '%{http_code}' "$@"; }
[ "$(code "$BASE/index.php")" = 302 ]; ok $? "board redirects to login when logged out"
[ "$(code -X POST -H 'Content-Type: application/json' -d '{"action":"urgent","id":"demo_001"}' "$BASE/save.php")" = 401 ]; ok $? "save.php refuses anonymous JSON (401)"

csrf_from() { grep -o 'name="csrf" value="[0-9a-f]*"' | head -1 | sed 's/.*value="//; s/"//'; }
LOGIN_CSRF="$(curl -s -c "$J" -b "$J" "$BASE/login.php" | csrf_from)"
[ -n "$LOGIN_CSRF" ]; ok $? "login form has CSRF token"
[ "$(code -c "$J" -b "$J" --data-urlencode "csrf=$LOGIN_CSRF" --data-urlencode user=admin --data-urlencode password=wrong "$BASE/login.php")" = 200 ]; ok $? "wrong password stays on login"
[ "$(code -c "$J" -b "$J" --data-urlencode "csrf=bad" --data-urlencode user=admin --data-urlencode "password=$PW" "$BASE/login.php")" = 403 ]; ok $? "login without valid CSRF is rejected (403)"
LOGIN_CSRF="$(curl -s -c "$J" -b "$J" "$BASE/login.php" | csrf_from)"
[ "$(code -c "$J" -b "$J" --data-urlencode "csrf=$LOGIN_CSRF" --data-urlencode user=admin --data-urlencode "password=$PW" "$BASE/login.php")" = 302 ]; ok $? "correct login redirects to board"

BOARD="$(curl -s -c "$J" -b "$J" "$BASE/index.php")"

# ---- Board is one colored column per stage ----
NSTAGES="$(php -r 'require "'"$ROOT"'/src/bootstrap.php"; echo count(pipeline()["stages"]);')"
[ "$(echo "$BOARD" | grep -o '<section class="column"' | wc -l)" = "$NSTAGES" ]; ok $? "board has one column per stage ($NSTAGES)"
[ "$(echo "$BOARD" | grep -o 'class="column" data-stage="[a-z0-9_]*" style="--stage:#[0-9a-fA-F]*' | sed 's/.*--stage://' | sort -u | wc -l)" = "$NSTAGES" ]; ok $? "every column has its own color"
echo "$BOARD" | grep -q 'class="tabs"'; [ $? -ne 0 ]; ok $? "no stage filter tabs on the board"
echo "$BOARD" | grep -q 'class="count"'; ok $? "each column header shows a count"
echo "$BOARD" | grep -q 'id="columns"'; ok $? "board scroller present (sideways scroll with sticky headers)"
[ "$(echo "$BOARD" | grep -o '<button type="button" class="pill" data-toggle="[a-z0-9_]*"' | wc -l)" = "$NSTAGES" ]; ok $? "top pill bar: one toggle button per stage"
echo "$BOARD" | grep -q 'class="pill pillAll" data-toggle="all"'; ok $? "top pill bar: All button"
[ "$(echo "$BOARD" | grep -o 'aria-pressed="true"' | wc -l)" = "$((NSTAGES+1))" ]; ok $? "top pill bar: buttons are toggles (aria-pressed) and start on"
[ "$(echo "$BOARD" | grep -o '<span class="dot"' | wc -l)" = "$NSTAGES" ]; ok $? "top pill bar: colored dot on each stage pill"
for st in $(php -r 'require "'"$ROOT"'/src/bootstrap.php"; foreach(pipeline()["stages"] as $s) echo $s["id"]," ";'); do
  PC="$(echo "$BOARD" | grep -o "data-toggle=\"$st\" aria-pressed=\"true\"[^<]*<span class=\"dot\"[^>]*></span>[^<]*<span class=\"n\">[0-9]*" | grep -o '[0-9]*$')"
  CC="$(echo "$BOARD" | awk -v st="data-stage=\"$st\"" 'index($0,st){f=1} f&&/<\/section>/{exit} f' | grep -o '<span class="count">[0-9]*' | grep -o '[0-9]*$')"
  [ -n "$PC" ] && [ "$PC" = "$CC" ]; ok $? "pill count for $st equals column count ($PC)"
done
grep -q 'cbcrmHiddenColumns' "$ROOT/public/assets/app.js" && grep -q 'localStorage' "$ROOT/public/assets/app.js"; ok $? "column visibility is remembered in localStorage"
grep -q "pointerdown" "$ROOT/public/assets/app.js" && grep -q "setPointerCapture" "$ROOT/public/assets/app.js" && ! grep -q "draggable=\"true\"" "$ROOT/public/index.php"; ok $? "drag and drop uses Pointer Events (touch, pen, mouse), not HTML5 drag"
echo "$BOARD" | grep -q 'data-stage="[a-z0-9_]*" data-id='; ok $? "cards know their stage (for drag targets)"
grep -q 'scroll-snap-type' "$ROOT/public/assets/app.css" && grep -q 'position:sticky;top:0' "$ROOT/public/assets/app.css"; ok $? "CSS has scroll snap and sticky column headers"
php -r 'require "'"$ROOT"'/src/bootstrap.php"; $bad=[]; $all=array_merge(["x"=>["stages"=>pipeline()["stages"]]], []); $c=require "'"$ROOT"'/config.example.php"; foreach($c["presets"] as $n=>$p){ foreach($p["stages"] as $st){ $bg=$st["color"]; $on=on_color($bg); $l1=color_luminance($bg); $l2=color_luminance($on); $r=(max($l1,$l2)+.05)/(min($l1,$l2)+.05); if($r<4.5) $bad[]="$n/$st[id] ".round($r,2); } $cols=array_map(fn($s)=>strtolower($s["color"]),$p["stages"]); if(count(array_unique($cols))!==count($cols)) $bad[]="$n duplicate colors"; } exit($bad?1:0);'; ok $? "preset header text has contrast of at least 4.5:1 and no duplicate colors"
FIRST="$(php -r 'require "'"$ROOT"'/src/bootstrap.php"; echo leads_all()[0]["name"];')"
echo "$BOARD" | grep -q "$FIRST"; ok $? "board shows demo record ($FIRST)"
CSRF="$(echo "$BOARD" | grep -o 'name="csrf-token" content="[0-9a-f]*"' | sed 's/.*content="//; s/"//')"
[ -n "$CSRF" ]; ok $? "board page carries CSRF meta token"

LEAD="$(curl -s -b "$J" "$BASE/lead.php?id=demo_001")"
echo "$LEAD" | grep -q "Timeline"; ok $? "lead detail page renders"
[ "$(code -b "$J" "$BASE/lead.php?id=nope")" = 404 ]; ok $? "unknown lead gives 404"

post_json() { curl -s -b "$J" -H 'Content-Type: application/json' -H "X-CSRF-Token: $1" -d "$2" "$BASE/save.php"; }
post_json "$CSRF" '{"action":"note","id":"demo_002","note":"Smoke test next step"}' | grep -q '"ok":true'; ok $? "card note saves (JSON + CSRF header)"
[ "$(code -b "$J" -H 'Content-Type: application/json' -d '{"action":"note","id":"demo_002","note":"x"}' "$BASE/save.php")" = 403 ]; ok $? "JSON save without CSRF is rejected (403)"
[ "$(code -b "$J" --data-urlencode "csrf=$CSRF" --data-urlencode action=add_note --data-urlencode id=demo_002 --data-urlencode "body=Timeline smoke note" "$BASE/save.php")" = 303 ]; ok $? "timeline note form posts"
curl -s -b "$J" "$BASE/lead.php?id=demo_002" | grep -q "Timeline smoke note"; ok $? "timeline note appears on lead page"

LAST_STAGE="$(php -r 'require "'"$ROOT"'/src/bootstrap.php"; echo array_key_last(pipeline()["stages"]);')"
post_json "$CSRF" "{\"action\":\"status\",\"id\":\"demo_002\",\"status\":\"$LAST_STAGE\"}" | grep -q '"ok":true'; ok $? "stage change to $LAST_STAGE"
curl -s -b "$J" "$BASE/index.php" | awk -v st="data-stage=\"$LAST_STAGE\"" 'index($0,st){f=1} f&&/<\/section>/{exit} f' | grep -q 'id="lead-demo_002"'; ok $? "moved card now sits in the $LAST_STAGE column"
post_json "$CSRF" '{"action":"status","id":"demo_002","status":"not_a_stage"}' | grep -q '"ok":false'; ok $? "invalid stage is refused"
php -r 'require "'"$ROOT"'/src/bootstrap.php"; $l=lead_find("demo_002"); exit(($l["status"]==="'"$LAST_STAGE"'" && $l["note"]==="Smoke test next step") ? 0 : 1);'; ok $? "data file shows new stage and note"
post_json "$CSRF" '{"action":"urgent","id":"demo_003"}' | grep -q '"ok":true'; ok $? "urgent toggle"

# ---- Follow-up dates and the Due focus filter ----
fu_code() { curl -s -o /dev/null -w '%{http_code}' -b "$J" -H 'Content-Type: application/json' -H "X-CSRF-Token: $CSRF" -d "$1" "$BASE/save.php"; }
fu_data() { php -r 'require "'"$ROOT"'/src/bootstrap.php"; $l=lead_find($argv[1]); echo $l["followup_at"] ?? "(none)";' "$1"; }
fu_rel() { php -r 'require "'"$ROOT"'/src/bootstrap.php"; echo date($argv[2], strtotime($argv[1]));' -- "$1" "${2:-Y-m-d}"; }
due_n() { curl -s -b "$J" "$BASE/index.php" | grep -o 'class="pill pillDue[^>]*>Due <span class="n">[0-9]*' | grep -o '[0-9]*$'; }
TODAY_FU="$(fu_rel today)"
FB="$(curl -s -b "$J" "$BASE/index.php")"
[ "$(echo "$FB" | grep -o 'class="fuBadge fu-overdue"' | wc -l)" = 2 ]; ok $? "follow-ups: seeded board shows 2 red Overdue badges"
[ "$(echo "$FB" | grep -o 'class="fuBadge fu-today"' | wc -l)" = 1 ]; ok $? "follow-ups: seeded board shows 1 amber Due today badge"
[ "$(echo "$FB" | grep -o 'class="fuBadge fu-upcoming"' | wc -l)" = 2 ]; ok $? "follow-ups: seeded board shows 2 muted upcoming badges"
echo "$FB" | grep -q 'class="fuBadge fu-none"'; ok $? "follow-ups: records without a date show a quiet '+ Follow-up' button (backward compatible)"
echo "$FB" | grep -q "Overdue · $(fu_rel '-2 days' 'M j')"; ok $? "follow-ups: Overdue badge text names the date"
echo "$FB" | grep -q '>Due today</button>'; ok $? "follow-ups: Due today badge text"
echo "$FB" | grep -q '<button type="button" class="pill pillDue hasOverdue" data-toggle="due" aria-pressed="false"'; ok $? "follow-ups: top-bar Due pill is a button with aria-pressed, highlighted while something is overdue"
[ "$(due_n)" = 3 ]; ok $? "follow-ups: Due pill counts overdue + due today (3)"
echo "$FB" | grep -q "window.CRM_TODAY = \"$TODAY_FU\""; ok $? "follow-ups: page hands the server's date to the browser ($TODAY_FU)"
SEED1="$(fu_data demo_001)"
echo "$FB" | grep -q "data-id=\"demo_001\" data-name=\"[^\"]*\" data-note=\"[^\"]*\" data-followup=\"$SEED1\""; ok $? "follow-ups: card carries its date (demo_001 = $SEED1)"
[ "$(echo "$FB" | grep -o 'data-preset="[a-z0-9]*"' | sort -u | tr '\n' ' ')" = 'data-preset="clear" data-preset="nextmon" data-preset="plus3" data-preset="tomorrow" ' ]; ok $? "follow-ups: bottom sheet has Tomorrow, +3 days, Next Mon and Clear"
echo "$FB" | grep -q 'id="fuDate"' && echo "$FB" | grep -q 'type="date"'; ok $? "follow-ups: bottom sheet has a native date input"
[ "$(echo "$FB" | grep -o 'class="colEmpty colEmptyDue"' | wc -l)" = "$NSTAGES" ]; ok $? "follow-ups: every column has a 'No follow-ups due' message for the Due filter"
echo "$FB" | grep -n 'assets/followup.js\|assets/app.js' | head -2 | tr -d '\n' | grep -q 'followup.js.*app.js'; ok $? "follow-ups: followup.js loads before app.js"
grep -q 'cbcrmDueOnly' "$ROOT/public/assets/app.js" && grep -q "fuHidden" "$ROOT/public/assets/app.js" && grep -q "fuHidden" "$ROOT/public/assets/app.css"; ok $? "follow-ups: Due filter is remembered (localStorage) and hides non-due cards"
curl -s -b "$J" "$BASE/lead.php?id=demo_001" | grep -q 'name="followup_at" type="date"'; ok $? "follow-ups: lead page has a follow-up date field"
# API: valid, invalid, clear
LEAD_FU="$(php -r 'require "'"$ROOT"'/src/bootstrap.php"; foreach (leads_all() as $l) { if (!isset($l["followup_at"]) && !in_array($l["id"], ["demo_001","demo_002","demo_003"], true)) { echo $l["id"]; break; } }')"
[ -n "$LEAD_FU" ]; ok $? "follow-ups: found a seeded record without a date to test with ($LEAD_FU)"
[ "$(fu_data $LEAD_FU)" = "(none)" ]; ok $? "follow-ups: a seeded record without followup_at has no such key (no migration)"
R1="$(post_json "$CSRF" "{\"action\":\"followup\",\"id\":\"$LEAD_FU\",\"followup_at\":\"$(fu_rel '+3 days')\"}")"
echo "$R1" | grep -q '"ok":true' && echo "$R1" | grep -q "\"followup_at\":\"$(fu_rel '+3 days')\""; ok $? "follow-ups: valid date saves and is echoed back"
[ "$(fu_data $LEAD_FU)" = "$(fu_rel '+3 days')" ]; ok $? "follow-ups: data file holds the date"
[ "$(fu_code "{\"action\":\"followup\",\"id\":\"$LEAD_FU\",\"followup_at\":\"2026-02-30\"}")" = 400 ]; ok $? "follow-ups: 2026-02-30 is refused (400)"
[ "$(fu_data $LEAD_FU)" = "$(fu_rel '+3 days')" ]; ok $? "follow-ups: refused date changed nothing"
for bad in '"2026-13-01"' '"2027-02-29"' '"12/09/2026"' '"tomorrow"' '"2026-1-5"' '20261209' '["2026-12-09"]' 'true'; do
  [ "$(fu_code "{\"action\":\"followup\",\"id\":\"$LEAD_FU\",\"followup_at\":$bad}")" = 400 ]; ok $? "follow-ups: $bad is refused (400)"
done
[ "$(fu_code "{\"action\":\"followup\",\"id\":\"$LEAD_FU\"}")" = 400 ]; ok $? "follow-ups: request without followup_at is refused (400), never clears by accident"
[ "$(fu_code '{"action":"followup","id":"nope","followup_at":"2026-12-09"}')" = 400 ]; ok $? "follow-ups: unknown record is refused (400)"
[ "$(code -b "$J" -H 'Content-Type: application/json' -d "{\"action\":\"followup\",\"id\":\"$LEAD_FU\",\"followup_at\":\"2030-01-01\"}" "$BASE/save.php")" = 403 ]; ok $? "follow-ups: save without CSRF token is refused (403)"
[ "$(fu_data $LEAD_FU)" = "$(fu_rel '+3 days')" ]; ok $? "follow-ups: refused saves changed nothing"
post_json "$CSRF" "{\"action\":\"note\",\"id\":\"$LEAD_FU\",\"note\":\"Keeps its date\"}" >/dev/null
[ "$(fu_data $LEAD_FU)" = "$(fu_rel '+3 days')" ]; ok $? "follow-ups: editing the note keeps the date"
post_json "$CSRF" "{\"action\":\"status\",\"id\":\"$LEAD_FU\",\"status\":\"$LAST_STAGE\"}" >/dev/null
[ "$(fu_data $LEAD_FU)" = "$(fu_rel '+3 days')" ]; ok $? "follow-ups: moving the card keeps the date"
# Due count and badges update with the data
post_json "$CSRF" "{\"action\":\"followup\",\"id\":\"$LEAD_FU\",\"followup_at\":\"$TODAY_FU\"}" >/dev/null
[ "$(due_n)" = 4 ]; ok $? "follow-ups: setting today raises the Due count to 4"
post_json "$CSRF" "{\"action\":\"followup\",\"id\":\"$LEAD_FU\",\"followup_at\":\"$(fu_rel yesterday)\"}" >/dev/null
curl -s -b "$J" "$BASE/index.php" | grep -q "Overdue · $(fu_rel yesterday 'M j')"; ok $? "follow-ups: yesterday shows 'Overdue · $(fu_rel yesterday 'M j')'"
post_json "$CSRF" "{\"action\":\"followup\",\"id\":\"$LEAD_FU\",\"followup_at\":\"$(fu_rel tomorrow)\"}" >/dev/null
[ "$(due_n)" = 3 ]; ok $? "follow-ups: moving it to tomorrow drops the Due count back to 3"
post_json "$CSRF" "{\"action\":\"followup\",\"id\":\"$LEAD_FU\",\"followup_at\":null}" | grep -q '"ok":true'; ok $? "follow-ups: null clears"
[ "$(fu_data $LEAD_FU)" = "(none)" ]; ok $? "follow-ups: cleared record has no followup_at key again"
post_json "$CSRF" "{\"action\":\"followup\",\"id\":\"$LEAD_FU\",\"followup_at\":\"$(fu_rel '+5 days')\"}" >/dev/null
post_json "$CSRF" "{\"action\":\"followup\",\"id\":\"$LEAD_FU\",\"followup_at\":\"\"}" | grep -q '"ok":true'; ok $? "follow-ups: empty string clears"
[ "$(fu_data $LEAD_FU)" = "(none)" ]; ok $? "follow-ups: empty string removed the date"
# The lead page form
[ "$(code -b "$J" --data-urlencode "csrf=$CSRF" --data-urlencode action=update --data-urlencode id=$LEAD_FU --data-urlencode "name=Form Renamed" --data-urlencode followup_at=2026-02-30 "$BASE/save.php")" = 400 ]; ok $? "follow-ups: lead form with 2026-02-30 is refused (400)"
php -r 'require "'"$ROOT"'/src/bootstrap.php"; exit(lead_find("'$LEAD_FU'")["name"] !== "Form Renamed" ? 0 : 1);'; ok $? "follow-ups: refused form saved nothing else either"
[ "$(code -b "$J" --data-urlencode "csrf=$CSRF" --data-urlencode action=update --data-urlencode id=$LEAD_FU --data-urlencode "name=Form Renamed" --data-urlencode "followup_at=$(fu_rel '+4 days')" "$BASE/save.php")" = 303 ]; ok $? "follow-ups: lead form with a real date saves"
[ "$(fu_data $LEAD_FU)" = "$(fu_rel '+4 days')" ]; ok $? "follow-ups: form saved the date"
curl -s -b "$J" "$BASE/lead.php?id=$LEAD_FU" | grep -q "name=\"followup_at\" type=\"date\" value=\"$(fu_rel '+4 days')\""; ok $? "follow-ups: lead page shows the saved date"
[ "$(code -b "$J" --data-urlencode "csrf=$CSRF" --data-urlencode action=update --data-urlencode id=$LEAD_FU --data-urlencode "followup_at=" "$BASE/save.php")" = 303 ]; ok $? "follow-ups: empty date field in the form clears it"
[ "$(fu_data $LEAD_FU)" = "(none)" ]; ok $? "follow-ups: form cleared the date"
# A value someone typed into the data file by hand must never break the board
php -r 'require "'"$ROOT"'/src/bootstrap.php"; lead_update("'$LEAD_FU'", function(array &$l){ $l["followup_at"]="garbage"; });'
[ "$(code -b "$J" "$BASE/index.php")" = 200 ] && [ "$(code -b "$J" "$BASE/lead.php?id=$LEAD_FU")" = 200 ]; ok $? "follow-ups: a bad value in the data file is ignored, board and lead page still load"
php -r 'require "'"$ROOT"'/src/bootstrap.php"; lead_update("'$LEAD_FU'", function(array &$l){ unset($l["followup_at"]); });'

# Twilio webhook: unsigned rejected, signed accepted, known number lands on the timeline.
[ "$(code -b "$J" --data-urlencode "csrf=$CSRF" --data-urlencode action=add_contact --data-urlencode id=demo_002 --data-urlencode contact_name=Test --data-urlencode contact_role=Helper --data-urlencode "contact_phone=(213) 555-0177" "$BASE/save.php")" = 303 ]; ok $? "add contact"
[ "$(code -d 'From=%2B12135550177&Body=hi' "$BASE/webhooks/twilio_sms.php")" = 403 ]; ok $? "unsigned Twilio webhook rejected (403)"
SIG="$(php -r 'require "'"$ROOT"'/src/bootstrap.php"; echo twilio_signature_for("'"$BASE"'/webhooks/twilio_sms.php", ["From"=>"+12135550177","Body"=>"Signed smoke text","MessageSid"=>"SMtest"], "'"$TOKEN"'");')"
curl -s -H "X-Twilio-Signature: $SIG" --data-urlencode 'From=+12135550177' --data-urlencode 'Body=Signed smoke text' --data-urlencode 'MessageSid=SMtest' "$BASE/webhooks/twilio_sms.php" | grep -q '<Response>'; ok $? "signed Twilio SMS accepted"
php -r 'require "'"$ROOT"'/src/bootstrap.php"; $l=lead_find("demo_002"); $b=array_column($l["timeline"] ?? [],"body"); exit(in_array("Signed smoke text",$b,true) && !empty($l["urgent"]) ? 0 : 1);'; ok $? "text from known number attached to that record and flagged urgent"
SIG2="$(php -r 'require "'"$ROOT"'/src/bootstrap.php"; echo twilio_signature_for("'"$BASE"'/webhooks/twilio_voice.php", ["From"=>"+12135550166"], "'"$TOKEN"'");')"
curl -s -H "X-Twilio-Signature: $SIG2" --data-urlencode 'From=+12135550166' "$BASE/webhooks/twilio_voice.php" | grep -q '<Record'; ok $? "signed voice webhook returns TwiML with Record"
SIG3="$(php -r 'require "'"$ROOT"'/src/bootstrap.php"; echo twilio_signature_for("'"$BASE"'/webhooks/twilio_sms.php", ["From"=>"+12135550155","Body"=>"Unknown smoke text"], "'"$TOKEN"'");')"
curl -s -o /dev/null -H "X-Twilio-Signature: $SIG3" --data-urlencode 'From=+12135550155' --data-urlencode 'Body=Unknown smoke text' "$BASE/webhooks/twilio_sms.php"
INBOX="$(curl -s -b "$J" "$BASE/inbox.php")"
echo "$INBOX" | grep -q 'Unknown smoke text' && echo "$INBOX" | grep -q 'Attach'; ok $? "text from unknown number shows in inbox with Attach"
ITEM="$(echo "$INBOX" | grep -o 'name="item_id" value="item_[0-9a-z_]*"' | head -1 | sed 's/.*value="//; s/"//')"
[ "$(code -b "$J" --data-urlencode "csrf=$CSRF" --data-urlencode action=create_from_item --data-urlencode "item_id=$ITEM" --data-urlencode "name=Inbox Smoke Person" "$BASE/save.php")" = 303 ]; ok $? "create record from inbox item"
curl -s -b "$J" "$BASE/index.php" | grep -q 'Inbox Smoke Person'; ok $? "new record from inbox is on the board"

# ---- Demo mode OFF (the default): nothing demo-related is reachable ----
curl -s "$BASE/login.php" | grep -q 'Try the demo'; [ $? -ne 0 ]; ok $? "demo off: login page has no demo button"
curl -s "$BASE/login.php" | grep -q 'demoBanner'; [ $? -ne 0 ]; ok $? "demo off: no demo banner"
DJ="$TMP/dj"; DC="$(curl -s -c "$DJ" -b "$DJ" "$BASE/login.php" | csrf_from)"
[ "$(code -c "$DJ" -b "$DJ" --data-urlencode "csrf=$DC" --data-urlencode action=demo "$BASE/login.php")" = 200 ]; ok $? "demo off: demo sign-in request is refused"
[ "$(code -b "$DJ" "$BASE/index.php")" = 302 ]; ok $? "demo off: still not signed in after demo request"
[ "$(code -b "$J" "$BASE/admin.php")" = 200 ]; ok $? "admin can open the status page"
curl -s -b "$J" "$BASE/index.php" | grep -q 'href="admin.php"'; ok $? "admin sees the Status link"
printf 'x' > "$TMP/up.txt"
[ "$(code -b "$J" -F "csrf=$CSRF" -F action=urgent -F id=demo_003 -F "file=@$TMP/up.txt" "$BASE/save.php")" = 400 ]; ok $? "file upload is refused (400)"
UPL="$(cd "$ROOT" && grep -rIlE 'move_uploaded_file|type="file"' --include='*.php' --include='*.js' public src tools 2>/dev/null)"; [ -z "$UPL" ]; ok $? "no upload code anywhere"
CRM_CONFIG="$TMP/config.php" php "$ROOT/tools/reset_demo.php" >/dev/null 2>&1; [ $? -ne 0 ]; ok $? "demo off: reset_demo.php refuses to run"
php -r 'require "'"$ROOT"'/src/bootstrap.php"; exit(lead_find("demo_002") ? 0 : 1);'; ok $? "demo off: data untouched by refused reset"

LOGOUT_OK=$(code -b "$J" -c "$J" --data-urlencode "csrf=$CSRF" "$BASE/logout.php"); [ "$LOGOUT_OK" = 302 ]; ok $? "logout"
[ "$(code -b "$J" "$BASE/index.php")" = 302 ]; ok $? "board locked again after logout"
# ---- Demo mode ON: separate config, data folder and server ----
PORT2=$((PORT+1)); BASE2="http://127.0.0.1:$PORT2"
cat > "$TMP/config_demo.php" <<PHP
<?php
\$c = require '$TMP/config.php';
\$c['demo_mode'] = true;
\$c['data_dir'] = '$TMP/data_demo';
\$c['demo_max_leads'] = 8;
\$c['demo_max_text'] = 200;
\$c['demo_writes_per_10min'] = 40;
\$c['demo_logins_per_hour'] = 8;
return \$c;
PHP
CRM_CONFIG="$TMP/config_demo.php" php "$ROOT/tools/seed_demo.php" "$PRESET" >/dev/null; ok $? "demo on: seed demo data"
SEEDCOUNT="$(CRM_CONFIG="$TMP/config_demo.php" php -r 'require "'"$ROOT"'/src/bootstrap.php"; echo count(leads_all());')"
CRM_CONFIG="$TMP/config_demo.php" php -S 127.0.0.1:$PORT2 -t "$ROOT/public" >"$TMP/server2.log" 2>&1 &
SRV2=$!
for i in $(seq 1 30); do curl -s -o /dev/null "$BASE2/login.php" && break; sleep 0.2; done
c2() { curl -s -o /dev/null -w '%{http_code}' "$@"; }
LP="$(curl -s "$BASE2/login.php")"
echo "$LP" | grep -q 'Try the demo'; ok $? "demo on: login page shows Try the demo"
echo "$LP" | grep -q 'fake data and it resets nightly'; ok $? "demo on: banner says fake data, resets nightly"
echo "$LP" | grep -q 'name="password"'; ok $? "demo on: admin login form still there"
# admin login still works
AJ="$TMP/aj"; AC="$(curl -s -c "$AJ" -b "$AJ" "$BASE2/login.php" | csrf_from)"
[ "$(c2 -c "$AJ" -b "$AJ" --data-urlencode "csrf=$AC" --data-urlencode user=admin --data-urlencode "password=$PW" "$BASE2/login.php")" = 302 ]; ok $? "demo on: admin password login still works"
[ "$(c2 -b "$AJ" "$BASE2/admin.php")" = 200 ]; ok $? "demo on: admin can open status page"
curl -s -b "$AJ" "$BASE2/admin.php" | grep -q 'ON (public demo'; ok $? "demo on: status page shows demo mode"
# demo sign-in without a password
DJ2="$TMP/dj2"; DC="$(curl -s -c "$DJ2" -b "$DJ2" "$BASE2/login.php" | csrf_from)"
[ "$(c2 -c "$DJ2" -b "$DJ2" --data-urlencode "csrf=$DC" --data-urlencode action=demo "$BASE2/login.php")" = 302 ]; ok $? "demo on: Try the demo signs in (302)"
[ "$(c2 -b "$DJ2" "$BASE2/index.php")" = 200 ]; ok $? "demo user sees the board"
BD="$(curl -s -b "$DJ2" "$BASE2/index.php")"
echo "$BD" | grep -q 'demoBanner'; ok $? "demo banner on the board"
echo "$BD" | grep -q 'href="admin.php"'; [ $? -ne 0 ]; ok $? "demo user has no Status link"
DCS="$(echo "$BD" | grep -o 'name="csrf-token" content="[0-9a-f]*"' | sed 's/.*content="//; s/"//')"
dpost() { curl -s -b "$DJ2" -H 'Content-Type: application/json' -H "X-CSRF-Token: $DCS" -d "$1" "$BASE2/save.php"; }
dpost "{\"action\":\"status\",\"id\":\"demo_002\",\"status\":\"$LAST_STAGE\"}" | grep -q '"ok":true'; ok $? "demo user can move a card"
dpost '{"action":"note","id":"demo_002","note":"Demo note"}' | grep -q '"ok":true'; ok $? "demo user can edit a card note"
[ "$(c2 -b "$DJ2" --data-urlencode "csrf=$DCS" --data-urlencode action=add_note --data-urlencode id=demo_002 --data-urlencode "body=Timeline from demo" "$BASE2/save.php")" = 303 ]; ok $? "demo user can add a timeline note"
dpost '{"action":"urgent","id":"demo_003"}' | grep -q '"ok":true'; ok $? "demo user can toggle urgent"

# demo visitors: same validation, same CSRF, same rate limits
dpost "{\"action\":\"followup\",\"id\":\"demo_004\",\"followup_at\":\"$(date -d '+3 days' +%Y-%m-%d)\"}" | grep -q '"ok":true'; ok $? "demo user can set a follow-up date"
[ "$(c2 -b "$DJ2" -H 'Content-Type: application/json' -H "X-CSRF-Token: $DCS" -d '{"action":"followup","id":"demo_004","followup_at":"2026-02-30"}' "$BASE2/save.php")" = 400 ]; ok $? "demo user: invalid follow-up date is refused (400)"
[ "$(c2 -b "$DJ2" -H 'Content-Type: application/json' -H "X-CSRF-Token: $DCS" -d '{"action":"followup","id":"demo_004","followup_at":"2030-01-01xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx"}' "$BASE2/save.php")" = 400 ]; ok $? "demo user: over-long follow-up text is refused (400), not trimmed into a date"
[ "$(c2 -b "$DJ2" -H 'Content-Type: application/json' -d '{"action":"followup","id":"demo_004","followup_at":"2030-01-01"}' "$BASE2/save.php")" = 403 ]; ok $? "demo user: follow-up without CSRF token is refused (403)"
dpost '{"action":"followup","id":"demo_004","followup_at":null}' | grep -q '"ok":true'; ok $? "demo user can clear a follow-up date"
# admin-only things are closed to the demo user
[ "$(c2 -b "$DJ2" "$BASE2/admin.php")" = 403 ]; ok $? "demo user gets 403 on admin.php"
[ "$(c2 -b "$DJ2" -H 'Content-Type: application/json' -H "X-CSRF-Token: $DCS" -d '{"action":"delete","id":"demo_001"}' "$BASE2/save.php")" = 403 ]; ok $? "demo user cannot run other actions (403)"
[ "$(c2 -b "$DJ2" -H 'Content-Type: application/json' -H "X-CSRF-Token: $DCS" -d '{"action":"set_password","password":"x"}' "$BASE2/save.php")" = 403 ]; ok $? "demo user cannot change a password (403)"
for u in config.php src/config.php data_demo/leads.json tools/reset_demo.php; do # PHP's built-in server falls back to index.php for unknown paths (nginx answers 404); either way no file content may leak
B="$(curl -s "$BASE2/$u")"; [ "$(c2 "$BASE2/$u")" != 200 ] && ! echo "$B" | grep -qE 'password_hash|<\?php'; ok $? "not served: /$u"; done
# Twilio stays off in demo mode even though a token and URL are configured
SIG="$(php -r 'require "'"$ROOT"'/src/bootstrap.php"; echo twilio_signature_for($argv[1], ["From"=>"+12135550177","Body"=>"x"], $argv[2]);' "$BASE2/webhooks/twilio_sms.php" "$TOKEN")"
[ "$(c2 -H "X-Twilio-Signature: $SIG" --data-urlencode From=+12135550177 --data-urlencode Body=x "$BASE2/webhooks/twilio_sms.php")" = 404 ]; ok $? "demo on: Twilio webhook stays off (404) even with a valid signature"
# caps
LONG="$(php -r 'echo str_repeat("a", 5000);')"
dpost "{\"action\":\"note\",\"id\":\"demo_004\",\"note\":\"$LONG\"}" >/dev/null
CONFIG_PATH="$TMP/config_demo.php"
CRM_CONFIG="$CONFIG_PATH" php -r 'require "'"$ROOT"'/src/bootstrap.php"; $l=lead_find("demo_004"); exit(mb_strlen($l["note"]) <= 200 && mb_strlen($l["note"]) > 0 ? 0 : 1);'; ok $? "note length is capped (200 in this test)"
N1="$(dpost '{"action":"create","name":"Cap Test 1"}')"; echo "$N1" | grep -q '"ok":true'; ok $? "demo user can create a record"
for i in 2 3; do dpost "{\"action\":\"create\",\"name\":\"Cap Test $i\"}" >/dev/null; done
[ "$(c2 -b "$DJ2" -H 'Content-Type: application/json' -H "X-CSRF-Token: $DCS" -d '{"action":"create","name":"Over the cap"}' "$BASE2/save.php")" = 409 ]; ok $? "record count is capped (409 at 8)"
# XSS: hostile input must come back escaped on every page
XSS='<script>alert(1)</script><img src=x onerror=alert(2)>"'"'"'><svg onload=alert(3)>'
dpost "$(php -r 'echo json_encode(["action"=>"update","id"=>"demo_001","name"=>$argv[1],"company"=>$argv[1],"email"=>$argv[1],"phone"=>$argv[1],"summary"=>$argv[1],"note"=>$argv[1]]);' "$XSS")" >/dev/null
curl -s -o /dev/null -b "$DJ2" --data-urlencode "csrf=$DCS" --data-urlencode action=add_note --data-urlencode id=demo_001 --data-urlencode "body=$XSS" "$BASE2/save.php"
curl -s -o /dev/null -b "$DJ2" --data-urlencode "csrf=$DCS" --data-urlencode action=add_contact --data-urlencode id=demo_001 --data-urlencode "contact_name=$XSS" --data-urlencode "contact_role=$XSS" --data-urlencode "contact_phone=$XSS" "$BASE2/save.php"
PAGES="$(curl -s -b "$DJ2" "$BASE2/index.php"; curl -s -b "$DJ2" "$BASE2/lead.php?id=demo_001"; curl -s -b "$DJ2" "$BASE2/inbox.php")"
echo "$PAGES" | grep -qE '<script>alert|<img src=x|<svg onload|onerror=alert\(2\)>'; [ $? -ne 0 ]; ok $? "XSS: no raw script, img or svg from user input in board, lead or inbox pages"
echo "$PAGES" | grep -q '&lt;script&gt;alert(1)&lt;/script&gt;'; ok $? "XSS: hostile text is shown escaped"
echo "$PAGES" | grep -o 'href="\(tel\|sms\):[^"]*"' | grep -vE '^href="(tel|sms):[0-9+]*"$' | grep -q .; [ $? -ne 0 ]; ok $? "XSS: tel/sms links contain only digits"
# rate limits (last, because they lock the test address out)
LIM=0; for i in $(seq 1 60); do r="$(c2 -b "$DJ2" -H 'Content-Type: application/json' -H "X-CSRF-Token: $DCS" -d '{"action":"urgent","id":"demo_003"}' "$BASE2/save.php")"; [ "$r" = 429 ] && { LIM=1; break; }; done; [ "$LIM" = 1 ]; ok $? "write rate limit returns 429"
LIMIT_HIT=0; for i in $(seq 1 12); do J3="$TMP/j3_$i"; C3="$(curl -s -c "$J3" -b "$J3" "$BASE2/login.php" | csrf_from)"; curl -s -c "$J3" -b "$J3" --data-urlencode "csrf=$C3" --data-urlencode action=demo "$BASE2/login.php" | grep -q 'Too many demo sign-ins' && { LIMIT_HIT=1; break; }; done; [ "$LIMIT_HIT" = 1 ]; ok $? "demo sign-in rate limit shows a message"
CRM_CONFIG="$CONFIG_PATH" php -r '$_SERVER["REMOTE_ADDR"]="test-address-a"; require "'"$ROOT"'/src/bootstrap.php"; $a=0; for($i=0;$i<10;$i++){ if(rate_limit_ok("unit",5,60)) $a++; } $_SERVER["REMOTE_ADDR"]="test-address-b"; exit($a===5 && rate_limit_ok("unit",5,60) ? 0 : 1);'; ok $? "per-address rate limit: 5 of 10 allowed, other address unaffected"
grep -q '127.0.0.1' "$TMP/data_demo/ratelimit.json"; [ $? -ne 0 ]; ok $? "rate-limit file stores no raw IP addresses"
# nightly reset restores the seeded data, clears limits
CRM_CONFIG="$CONFIG_PATH" php "$ROOT/tools/reset_demo.php" >/dev/null; ok $? "reset_demo.php runs when demo is on"
CRM_CONFIG="$CONFIG_PATH" php -r 'require "'"$ROOT"'/src/bootstrap.php"; $a=leads_all(); $bad=array_filter($a, fn($l)=>!preg_match("/^demo_\d+$/",$l["id"]) || strpos($l["name"],"<")!==false); exit(count($a)==(int)$argv[1] && !$bad ? 0 : 1);' "$SEEDCOUNT"; ok $? "reset removed visitor changes and restored the seeded records"
CRM_CONFIG="$CONFIG_PATH" php -r 'require "'"$ROOT"'/src/bootstrap.php"; $l=lead_find("demo_004"); exit(($l["followup_at"] ?? "") === date("Y-m-d", strtotime("+2 days")) ? 0 : 1);'; ok $? "reset restored the seeded follow-up dates, dated from today"
C4="$(curl -s -c "$TMP/j4" -b "$TMP/j4" "$BASE2/login.php" | csrf_from)"
[ "$(c2 -c "$TMP/j4" -b "$TMP/j4" --data-urlencode "csrf=$C4" --data-urlencode action=demo "$BASE2/login.php")" = 302 ]; ok $? "demo sign-in works again after reset (limits cleared)"
DL="$(c2 -b "$DJ2" -c "$DJ2" --data-urlencode "csrf=$DCS" "$BASE2/logout.php")"; [ "$DL" = 302 ]; ok $? "demo user can log out"
grep -iE 'fatal|warning|notice|deprecated' "$TMP/server2.log" > "$TMP/errs2"; [ ! -s "$TMP/errs2" ]; ok $? "no PHP warnings or errors in demo server log"
[ -s "$TMP/errs2" ] && sed 's/^/    /' "$TMP/errs2" >> "$REPORT"

grep -iE 'fatal|warning|notice|deprecated' "$TMP/server.log" > "$TMP/errs" ; [ ! -s "$TMP/errs" ]; ok $? "no PHP warnings or errors in server log"
[ -s "$TMP/errs" ] && sed 's/^/    /' "$TMP/errs" >> "$REPORT"

log ""; log "PASSED=$PASS FAILED=$FAIL"
[ "$FAIL" = 0 ] && log "STATUS=PASS" || log "STATUS=FAIL"
sha256sum "$REPORT" | awk '{print "REPORT_SHA256=" $1}' >> "$REPORT"
echo "$REPORT"
[ "$FAIL" = 0 ] && echo PASS || { echo "FAIL ($FAIL)"; exit 1; }
