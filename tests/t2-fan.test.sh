#!/usr/bin/env bash
# Tests for t2-fan. Run with tests/run.sh, or this file on its own.
# No root, no network, no real fans: every test reads and writes a fake /sys
# (T2FAN_SYS) and a copy of t2-fan whose /etc, /usr and /var paths point
# into the test folder. systemctl and systemd-notify are stubs.

# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"
ROOT=$TEST_TMP/root
FAN=$TEST_TMP/t2-fan

# ------------------------------------------------------------- fake systems
# A T2 Mac's PCI device and a coretemp sensor at 65 °C, plus one SMC driver:
#   mk_sys DIR macsmc [Y|N]   macsmc_hwmon, fan_control as given (default N)
#   mk_sys DIR applesmc       applesmc's files on the parent device
#   mk_sys DIR none           no SMC fan driver
# Both fans start in manual mode at 3000 RPM, as if a curve were running.
mk_sys() {
    local d=$1 drv=$2 h n
    rm -rf -- "$d"
    mkdir -p "$d/bus/pci/devices/0000:01:00.1" "$d/class/hwmon/hwmon0"
    echo 0x106b > "$d/bus/pci/devices/0000:01:00.1/vendor"
    echo 0x1801 > "$d/bus/pci/devices/0000:01:00.1/device"
    h=$d/class/hwmon/hwmon0
    echo coretemp > "$h/name"
    echo 'Core 0' > "$h/temp1_label"; echo 50000 > "$h/temp1_input"
    echo 'Package id 0' > "$h/temp2_label"; echo 65000 > "$h/temp2_input"
    case $drv in
        macsmc)
            h=$d/class/hwmon/hwmon5; mkdir -p "$h" "$d/module/macsmc_hwmon/parameters"
            echo macsmc_hwmon > "$h/name"
            echo "${3:-N}" > "$d/module/macsmc_hwmon/parameters/fan_control" ;;
        applesmc)
            h=$d/devices/platform/applesmc.768; mkdir -p "$h" "$d/class/hwmon/hwmon6"
            echo applesmc > "$d/class/hwmon/hwmon6/name"
            ln -s ../../../devices/platform/applesmc.768 "$d/class/hwmon/hwmon6/device" ;;
        none) return 0 ;;
    esac
    for n in 1 2; do
        echo $((1900 + n * 100)) > "$h/fan${n}_input"
        echo $((n == 1 ? 1200 : 2000)) > "$h/fan${n}_min"
        echo 6000 > "$h/fan${n}_max"
        echo "$( ((n == 1)) && echo Left || echo Right)" > "$h/fan${n}_label"
        if [[ $drv == macsmc ]]; then echo 3000 > "$h/fan${n}_target"
        else echo 1 > "$h/fan${n}_manual"; echo 3000 > "$h/fan${n}_output"; fi
    done
}
MS=$TEST_TMP/sys/macsmc/class/hwmon/hwmon5
AS=$TEST_TMP/sys/applesmc/devices/platform/applesmc.768
targets() { cat "$1/fan1_target" "$1/fan2_target" | paste -sd' '; }  # $1 = fan dir

# A fresh /etc, /usr/local/bin and /var/lib under $ROOT.
reset_root() {
    rm -rf -- "$ROOT"
    mkdir -p "$ROOT"/{usr/local/bin,usr/bin,etc/systemd/system,etc/modprobe.d,var/lib}
    : > "$TEST_TMP/log/systemctl"
}

# The copy of t2-fan, with its fixed paths moved under $ROOT. If the paths
# in t2-fan change and the copy would still point at the real ones, stop
# here rather than let add/remove touch the real system.
sed -E "s#^(readonly (BIN|UNIT_FILE|MODPROBE_FILE|STATE_DIR|T2FANRD_BIN)=)/#\1$ROOT/#" "$REPO/t2-fan" > "$FAN"
moved=$(diff "$REPO/t2-fan" "$FAN" | grep -c '^>')
if ((moved != 5)) || grep -qE '^readonly [A-Z_]+=/(etc|usr|var)/' "$FAN"; then
    bad "test copy of t2-fan: moved $moved of 5 fixed paths; t2-fan's paths changed, update this test"
    summary; exit 1
fi

stub systemctl <<'EOF'
#!/usr/bin/env bash
# Logs every call. is-enabled/is-active: t2fanrd.service is $T_T2FANRD
# (enabled, disabled, or unset for "no such unit"); other units don't exist.
echo "systemctl $*" >> "$TEST_TMP/log/systemctl"
[[ $1 == is-enabled || $1 == is-active ]] || exit 0
q=; for a; do [[ $a == -q ]] && q=1; done
s=; [[ $1 == is-enabled && ${*: -1} == t2fanrd.service ]] && s=${T_T2FANRD:-}
[[ -n $s ]] || exit 1
[[ -n $q ]] || echo "$s"
[[ $s == enabled ]]
EOF
stub systemd-notify <<'EOF'
#!/usr/bin/env bash
echo "NOTIFY $*"
EOF

# fan_env CMD...: run CMD in a subshell with the t2-fan copy sourced, the
# stubs first in PATH and the fake /sys (default: macsmc). sleep returns at
# once; with T_LOOP=N set, each of the curve loop's sleeps prints every fan
# target ("SEEN fan1_target=3600 pass=1"), and the Nth exits, which runs the
# loop's exit trap just as a stop or crash would. T_TEMPS="m°C ..." sets the
# CPU temperature for passes 2, 3, ...
fan_env() {
    (
        export PATH=$TEST_TMP/bin:$PATH
        export T2FAN_SYS=${T2FAN_SYS:-$TEST_TMP/sys/macsmc}
        export T2FAN_CONF=$ROOT/etc/t2-fan.conf T2FAN_CURVE_CONF=$ROOT/etc/t2fand.conf
        # shellcheck source=../t2-fan
        source "$FAN"
        T_PASS=0
        sleep() {
            [[ -n ${T_LOOP:-} ]] || return 0
            local f; local -a temps=(${T_TEMPS:-})
            T_PASS=$((T_PASS + 1))
            for f in "$T2FAN_SYS"/class/hwmon/*/fan*_target; do echo "SEEN ${f##*/}=$(<"$f") pass=$T_PASS"; done
            ((T_PASS < T_LOOP)) || exit 0
            echo "${temps[T_PASS - 1]}" > "$T2FAN_SYS/class/hwmon/hwmon0/temp2_input"
        }
        "$@"
    )
}
conf() { printf '%s\n' "$@" > "$ROOT/etc/t2-fan.conf"; }
curve_conf() { printf '%s\n' "$@" > "$ROOT/etc/t2fand.conf"; }
reset_root

section "syntax"
expect "bash -n t2-fan" 0 -- bash -n "$REPO/t2-fan"
expect "--help prints usage" 0 't2-fan add' 't2-fan status' '!managed-by' -- "$REPO/t2-fan" --help
expect "unknown command: usage, exit 1" 1 't2-fan add' -- "$REPO/t2-fan" bogus
if command -v systemd-analyze >/dev/null; then
    # ExecStart must exist for verify; the copy's BIN does once written.
    fan_env bash -c 'source "$1"; install -m 755 "$1" "$BIN"; unit_body' _ "$FAN" > "$TEST_TMP/t2-fan.service"
    expect "the unit passes systemd-analyze verify" 0 '!t2-fan.service' \
        -- systemd-analyze verify --man=no "$TEST_TMP/t2-fan.service"
    reset_root
else
    skip "systemd-analyze verify" "systemd-analyze not installed"
fi

section "the curve (curve_speed: temp low high shape full min max)"
cs() { expect "$1" 0 "^$2\$" -- fan_env curve_speed "${@:3}"; }
cs "linear, halfway"              3600 65000 55 75 linear false 1200 6000
cs "exponential, halfway"         2400 65000 55 75 exponential false 1200 6000
cs "logarithmic, halfway"         4594 65000 55 75 logarithmic false 1200 6000
cs "at low_temp: minimum"         1200 55000 55 75 linear false 1200 6000
cs "below low_temp: minimum"      1200 20000 55 75 exponential false 1200 6000
cs "at high_temp: maximum"        6000 75000 55 75 logarithmic false 1200 6000
cs "above high_temp: maximum"     6000 99000 55 75 linear false 1200 6000
cs "always_full_speed: maximum"   6000 20000 55 75 linear true 1200 6000
cs "never below the minimum"      2000 0 55 75 logarithmic false 2000 6000

section "t2fand.conf (curve_settings)"
curve_conf '[Fan1]' 'low_temp=50' 'high_temp = 80' 'speed_curve=exponential' 'always_full_speed=false' \
    '' '[Fan2]' 'low_temp=70' 'high_temp=60' 'speed_curve=cubic' 'always_full_speed=true'
expect "fan 1 as written"                      0 '^50 80 exponential false$' -- fan_env curve_settings 1
expect "fan 2: high <= low warns, uses 55/75; unknown shape is linear" 0 'high_temp must exceed low_temp' \
    '^55 75 linear true$' -- fan_env curve_settings 2
curve_conf '[Fan1]' 'speed_curve=logarithmic' '[Fan2]' 'high_temp=90' 'always_full_speed=true'
expect "a section with only speed_curve keeps it" 0 '^55 75 logarithmic false$' -- fan_env curve_settings 1
expect "a section with only high_temp, full speed" 0 '^55 90 linear true$' -- fan_env curve_settings 2
expect "fan 3, no section: t2fanrd's defaults" 0 '^55 75 linear false$' -- fan_env curve_settings 3
rm -f -- "$ROOT/etc/t2fand.conf"
expect "no t2fand.conf: t2fanrd's defaults"    0 '^55 75 linear false$' -- fan_env curve_settings 1

section "t2-fan.conf (conf_mode, conf_interval, conf_ramp_down)"
expect "no config: smc"              0 '^smc$'   -- fan_env conf_mode
expect "no config: interval 2"       0 '^2$'     -- fan_env conf_interval
expect "no config: ramp-down 50"     0 '^50$'    -- fan_env conf_ramp_down
for r in 0 120 050; do
    conf "RAMP_DOWN=$r"
    expect "RAMP_DOWN=$r" 0 "^$((10#$r))\$" '!warning' -- fan_env conf_ramp_down
done
for r in fast -5 10000; do
    conf "RAMP_DOWN=$r"
    expect "RAMP_DOWN=$r: warns, 50" 0 'not 0-9999' '^50$' -- fan_env conf_ramp_down
done
conf 'MODE=curve   # a comment' '  INTERVAL=5' '#MODE=smc'
expect "MODE=curve, comment ignored" 0 '^curve$' -- fan_env conf_mode
expect "INTERVAL=5"                  0 '^5$'     -- fan_env conf_interval
conf 'MODE=fast' 'INTERVAL=11'
expect "MODE=fast: warns, smc"       0 'MODE=fast .* not smc or curve' '^smc$' -- fan_env conf_mode
expect "INTERVAL=11: warns, 2"       0 'not 1-10' '^2$' -- fan_env conf_interval
conf "MODE=\$(touch $TEST_TMP/ran)" 'INTERVAL=`touch '"$TEST_TMP"'/ran`'
expect "the config is read, not run" 0 '^smc$' -- fan_env conf_mode
fan_env conf_interval >/dev/null 2>&1
[[ ! -e $TEST_TMP/ran ]] && ok "  ...nothing in it ran" || bad "  ...a command in the config ran"
reset_root

section "detection (fake /sys)"
mk_sys "$TEST_TMP/sys/macsmc" macsmc
mk_sys "$TEST_TMP/sys/applesmc" applesmc
mk_sys "$TEST_TMP/sys/none" none
expect "macsmc"                  0 '^macsmc$'   -- fan_env detect_driver
expect "applesmc"                0 '^applesmc$' -- with_env T2FAN_SYS="$TEST_TMP/sys/applesmc" fan_env detect_driver
expect "neither"                 0 '^none$'     -- with_env T2FAN_SYS="$TEST_TMP/sys/none" fan_env detect_driver
expect "applesmc's files are on the parent device" 0 "^$AS\$" \
    -- with_env T2FAN_SYS="$TEST_TMP/sys/applesmc" fan_env applesmc_dir
mk_sys "$TEST_TMP/sys/nofans" macsmc; rm -f "$TEST_TMP"/sys/nofans/class/hwmon/hwmon5/fan*
expect "macsmc without fan files: none" 0 '^none$' -- with_env T2FAN_SYS="$TEST_TMP/sys/nofans" fan_env detect_driver
expect "T2 controller found"     0 -- fan_env is_t2
echo 0x8086 > "$TEST_TMP/sys/none/bus/pci/devices/0000:01:00.1/vendor"
expect "no T2 controller"        1 -- with_env T2FAN_SYS="$TEST_TMP/sys/none" fan_env is_t2
mkdir -p "$TEST_TMP/fans"; for n in 1 2 10 3; do : > "$TEST_TMP/fans/fan${n}_input"; done
expect "fans in number order"    0 '^1 2 3 10$' -- bash -c 'source "$1"; fan_numbers "$2" | paste -sd" "' _ "$FAN" "$TEST_TMP/fans"
expect "CPU: the package sensor, not core 0" 0 '^65000$' -- fan_env cpu_temp
rm -f "$TEST_TMP"/sys/none/class/hwmon/hwmon0/temp*_label
expect "CPU: temp1 without labels" 0 '^50000$' -- with_env T2FAN_SYS="$TEST_TMP/sys/none" fan_env cpu_temp

section "handing fans back to the SMC (restore_auto)"
mk_sys "$TEST_TMP/sys/macsmc" macsmc Y
expect "macsmc: every target set to 0" 0 -- fan_env restore_auto
[[ $(targets "$MS") == '0 0' ]] && ok "  ...targets are 0 0" || bad "  ...targets are $(targets "$MS")"
mk_sys "$TEST_TMP/sys/macsmc" macsmc N
expect "macsmc, fan_control off: nothing written" 0 -- fan_env restore_auto
[[ $(targets "$MS") == '3000 3000' ]] && ok "  ...targets unchanged" || bad "  ...targets are $(targets "$MS")"
expect "applesmc: every fan out of manual mode" 0 -- with_env T2FAN_SYS="$TEST_TMP/sys/applesmc" fan_env restore_auto
[[ $(cat "$AS/fan1_manual" "$AS/fan2_manual" | paste -sd' ') == '0 0' ]] && ok "  ...fanN_manual are 0 0" \
    || bad "  ...fanN_manual are $(cat "$AS"/fan*_manual | paste -sd' ')"
expect "no driver: nothing to do" 0 -- with_env T2FAN_SYS="$TEST_TMP/sys/none" fan_env restore_auto
if ((EUID != 0)); then
    mk_sys "$TEST_TMP/sys/macsmc" macsmc Y; chmod 444 "$MS/fan1_target"
    expect "a refused write: warns, exit 1, still does the other fan" 1 'fan 1: could not hand back' \
        -- fan_env restore_auto
    [[ $(<"$MS/fan2_target") == 0 ]] && ok "  ...fan 2 is 0" || bad "  ...fan 2 is $(<"$MS/fan2_target")"
    expect "restore-auto command: exit 1" 1 -- fan_env main restore-auto
else
    skip "refused write" "root can write read-only files"
fi

section "run (the service's main process)"
reset_root
mk_sys "$TEST_TMP/sys/macsmc" macsmc Y
expect "smc mode: fans handed back, exit 0" 0 'mode: smc' 'the SMC controls the fans' -- fan_env main run
[[ $(targets "$MS") == '0 0' ]] && ok "  ...targets are 0 0" || bad "  ...targets are $(targets "$MS")"
expect "no driver: SMC keeps control, exit 0" 0 'no SMC fan driver found' \
    -- with_env T2FAN_SYS="$TEST_TMP/sys/none" fan_env main run

conf MODE=curve
mk_sys "$TEST_TMP/sys/macsmc" macsmc N
expect "curve: turns fan_control on, sets each fan's speed" 0 'enabled macsmc_hwmon fan_control' \
    'fan 1: 55-75 °C linear, 1200-6000 RPM' 'SEEN fan1_target=3600' 'SEEN fan2_target=4000' \
    'NOTIFY WATCHDOG_USEC=10000000' 'NOTIFY WATCHDOG=1' \
    -- with_env T_LOOP=1 NOTIFY_SOCKET=/fake fan_env main run
[[ $(<"$TEST_TMP/sys/macsmc/module/macsmc_hwmon/parameters/fan_control") == Y ]] \
    && ok "  ...fan_control is Y" || bad "  ...fan_control not turned on"
[[ $(targets "$MS") == '0 0' ]] && ok "  ...on exit, targets back to 0 0" || bad "  ...on exit, targets are $(targets "$MS")"

curve_conf '[Fan1]' 'speed_curve=exponential' '[Fan2]' 'always_full_speed=true'
conf MODE=curve INTERVAL=1
mk_sys "$TEST_TMP/sys/macsmc" macsmc Y
expect "curve from t2fand.conf, INTERVAL=1" 0 'SEEN fan1_target=2400' 'SEEN fan2_target=6000' \
    'NOTIFY WATCHDOG_USEC=5000000' -- with_env T_LOOP=1 NOTIFY_SOCKET=/fake fan_env main run
rm -f -- "$ROOT/etc/t2fand.conf"; conf MODE=curve

# ramp_target WANT LAST STEP
expect "ramp: first pass, no limit"        0 '^1250$' -- fan_env ramp_target 1250 '' 100
expect "ramp: speeding up is immediate"    0 '^6336$' -- fan_env ramp_target 6336 1250 100
expect "ramp: slowing down, limited"       0 '^6236$' -- fan_env ramp_target 1250 6336 100
expect "ramp: a small drop is taken whole" 0 '^1250$' -- fan_env ramp_target 1250 1300 100
expect "ramp: step 0, no limit"            0 '^1250$' -- fan_env ramp_target 1250 6336 0

conf MODE=curve INTERVAL=2 RAMP_DOWN=50
mk_sys "$TEST_TMP/sys/macsmc" macsmc Y; echo 99000 > "$TEST_TMP/sys/macsmc/class/hwmon/hwmon0/temp2_input"
expect "loop: hot, then cool: slows down 100 RPM per 2 s pass" 0 'slowing down by at most 50 RPM/s' \
    'SEEN fan1_target=6000 pass=1' 'SEEN fan1_target=5900 pass=2' 'SEEN fan1_target=5800 pass=3' \
    'SEEN fan2_target=5800 pass=3' -- with_env T_LOOP=3 T_TEMPS='20000 20000' fan_env main run
mk_sys "$TEST_TMP/sys/macsmc" macsmc Y; echo 20000 > "$TEST_TMP/sys/macsmc/class/hwmon/hwmon0/temp2_input"
expect "loop: cool, then hot: up at once" 0 'SEEN fan1_target=1200 pass=1' 'SEEN fan1_target=6000 pass=2' \
    -- with_env T_LOOP=2 T_TEMPS='99000' fan_env main run
mk_sys "$TEST_TMP/sys/macsmc" macsmc Y; echo 56000 > "$TEST_TMP/sys/macsmc/class/hwmon/hwmon0/temp2_input"
expect "loop: 56/54 °C flapping (seen on real fans): 100 RPM swings, not 240" 0 'SEEN fan1_target=1440 pass=1' \
    'SEEN fan1_target=1340 pass=2' 'SEEN fan1_target=1440 pass=3' 'SEEN fan1_target=1340 pass=4' \
    -- with_env T_LOOP=4 T_TEMPS='54000 56000 54000' fan_env main run
conf MODE=curve RAMP_DOWN=0
mk_sys "$TEST_TMP/sys/macsmc" macsmc Y; echo 99000 > "$TEST_TMP/sys/macsmc/class/hwmon/hwmon0/temp2_input"
expect "loop: RAMP_DOWN=0 follows the curve at once" 0 '!slowing down' 'SEEN fan1_target=6000 pass=1' \
    'SEEN fan1_target=1200 pass=2' -- with_env T_LOOP=2 T_TEMPS='20000' fan_env main run
[[ $(targets "$MS") == '0 0' ]] && ok "  ...on exit, targets back to 0 0" || bad "  ...on exit, targets are $(targets "$MS")"
conf MODE=curve

mk_sys "$TEST_TMP/sys/macsmc" macsmc Y
echo '1200.000' > "$MS/fan1_min"; echo '6000.000' > "$MS/fan1_max"
expect "min/max with decimals" 0 'SEEN fan1_target=3600' -- with_env T_LOOP=1 fan_env main run

mk_sys "$TEST_TMP/sys/macsmc" macsmc Y
rm -f "$TEST_TMP"/sys/macsmc/class/hwmon/hwmon0/temp*_input
expect "CPU temperature unreadable: exit 1" 1 'cannot read CPU temperature' -- with_env T_LOOP=1 fan_env main run
[[ $(targets "$MS") == '0 0' ]] && ok "  ...targets back to 0 0" || bad "  ...targets are $(targets "$MS")"

if ((EUID != 0)); then
    mk_sys "$TEST_TMP/sys/macsmc" macsmc Y; chmod 444 "$MS/fan2_target"
    expect "fan speed write refused: exit 1" 1 'fan 2: write of 4000 RPM refused' -- with_env T_LOOP=1 fan_env main run
    [[ $(<"$MS/fan1_target") == 0 ]] && ok "  ...fan 1 back to 0" || bad "  ...fan 1 is $(<"$MS/fan1_target")"
    mk_sys "$TEST_TMP/sys/macsmc" macsmc N; chmod 444 "$TEST_TMP/sys/macsmc/module/macsmc_hwmon/parameters/fan_control"
    expect "fan_control can't be turned on: exit 1" 1 'cannot enable macsmc_hwmon fan_control' -- fan_env main run
else
    skip "refused writes" "root can write read-only files"
fi

mk_sys "$TEST_TMP/sys/applesmc" applesmc
expect "applesmc, no t2fanrd: SMC keeps control" 0 't2fanrd not installed' \
    -- with_env T2FAN_SYS="$TEST_TMP/sys/applesmc" fan_env main run
printf '#!/usr/bin/env bash\necho T2FANRD RAN\n' > "$ROOT/usr/bin/t2fanrd"; chmod +x "$ROOT/usr/bin/t2fanrd"
expect "applesmc with t2fanrd: hands over to it" 0 'handing over to t2fanrd' 'T2FANRD RAN' \
    -- with_env T2FAN_SYS="$TEST_TMP/sys/applesmc" fan_env main run

section "add and remove (files under the test folder, systemctl stubbed)"
reset_root; mk_sys "$TEST_TMP/sys/macsmc" macsmc N
expect "--mode needs smc or curve" 1 '--mode needs smc or curve' -- fan_env main add --mode fast
expect "unknown option"            1 'unknown option for add'    -- fan_env main add --bogus
expect "not a T2 Mac"              1 'no Apple T2 controller'    -- with_env T2FAN_SYS="$TEST_TMP/sys/none" fan_env main add
[[ -z $(find "$ROOT" -type f) ]] && ok "  ...nothing written" || bad "  ...files written: $(find "$ROOT" -type f)"
expect "not a T2 Mac, --force"     0 'enabled and restarted'     -- with_env T2FAN_SYS="$TEST_TMP/sys/none" fan_env main add --force

reset_root
expect "add --mode curve" 0 'wrote .*t2-fan.conf \(MODE=curve\)' 'fan_control=1 at boot' '^SMC driver: +macsmc' \
    -- with_env T_T2FANRD=enabled fan_env main add --mode curve
grep -qx 'MODE=curve' "$ROOT/etc/t2-fan.conf" && ok "  ...config has MODE=curve" || bad "  ...config lacks MODE=curve"
grep -qx 'options macsmc_hwmon fan_control=1' "$ROOT/etc/modprobe.d/t2-fan.conf" \
    && ok "  ...modprobe file sets fan_control=1" || bad "  ...no modprobe file"
[[ $(stat -c %a "$ROOT/usr/local/bin/t2-fan") == 755 ]] && cmp -s "$FAN" "$ROOT/usr/local/bin/t2-fan" \
    && ok "  ...script installed, mode 755" || bad "  ...script not installed as expected"
grep -qx "ExecStopPost=$ROOT/usr/local/bin/t2-fan restore-auto" "$ROOT/etc/systemd/system/t2-fan.service" \
    && ok "  ...unit hands fans back on every stop" || bad "  ...unit lacks ExecStopPost"
[[ $(<"$ROOT/var/lib/t2-fan/t2fanrd-enabled") == enabled ]] && ok "  ...remembered t2fanrd was enabled" \
    || bad "  ...t2fanrd state not saved"
got=$(grep -v ' is-' "$TEST_TMP/log/systemctl" | sed 's/^systemctl //' | paste -sd'|')
want='disable --now -q t2fanrd.service|daemon-reload|enable -q t2-fan.service|restart t2-fan.service'
[[ $got == "$want" ]] && ok "  ...systemctl: disable t2fanrd, reload, enable, restart" || bad "  ...systemctl calls: $got"

: > "$TEST_TMP/log/systemctl"
grep -qx 'RAMP_DOWN=50' "$ROOT/etc/t2-fan.conf" && ok "  ...config has RAMP_DOWN=50" || bad "  ...config lacks RAMP_DOWN=50"
sed -i 's/^RAMP_DOWN=.*/RAMP_DOWN=120/' "$ROOT/etc/t2-fan.conf"
expect "add with no --mode keeps curve" 0 '\(MODE=curve\)' '^slow-down limit: +120 RPM/s' \
    -- with_env T_T2FANRD=disabled fan_env main add
grep -qx 'RAMP_DOWN=120' "$ROOT/etc/t2-fan.conf" && ok "  ...and keeps RAMP_DOWN=120" || bad "  ...RAMP_DOWN not kept"
[[ $(<"$ROOT/var/lib/t2-fan/t2fanrd-enabled") == enabled ]] && ok "  ...t2fanrd's first state kept" \
    || bad "  ...t2fanrd state overwritten"
expect "add --mode smc" 0 '\(MODE=smc\)' 'removed .*modprobe.d/t2-fan.conf' -- with_env T_T2FANRD=disabled fan_env main add --mode smc
expect "remove" 0 'removed .*t2-fan.service' 're-enabled t2fanrd.service' 'the SMC controls the fans' \
    -- with_env T_T2FANRD=disabled fan_env main remove
left=$(find "$ROOT" -type f)
[[ -z $left ]] && ok "  ...every file removed" || bad "  ...left behind: $left"
[[ ! -e $ROOT/var/lib/t2-fan ]] && ok "  ...state folder removed" || bad "  ...state folder left"
grep -q 'enable -q t2fanrd.service' "$TEST_TMP/log/systemctl" && ok "  ...ran systemctl enable t2fanrd" \
    || bad "  ...didn't re-enable t2fanrd"

reset_root
expect "t2fanrd wasn't enabled: add leaves it alone" 0 '!t2fanrd.service \(t2-fan' \
    -- with_env T_T2FANRD=disabled fan_env main add
expect "...and remove doesn't enable it" 0 '!re-enabled' -- with_env T_T2FANRD=disabled fan_env main remove

reset_root
printf 'options macsmc_hwmon something=1\n' > "$ROOT/etc/modprobe.d/t2-fan.conf"
expect "someone else's file: add refuses to overwrite" 1 'was not created by t2-fan; refusing' \
    -- fan_env main add --mode curve
expect "...and remove leaves it" 0 'was not created by t2-fan; leaving it alone' -- fan_env main remove
grep -q something=1 "$ROOT/etc/modprobe.d/t2-fan.conf" && ok "  ...file unchanged" || bad "  ...file changed"

section "status"
reset_root; mk_sys "$TEST_TMP/sys/macsmc" macsmc Y
expect "fake macsmc: report and fan table" 0 '^SMC driver: +macsmc' '^mode \(config\): +! not installed' \
    '^fan_control: +✓ Y( |$)' '^CPU package: +65 °C' '^1 +Left +2000 +1200 +6000 +3000$' \
    '^2 +Right +2100 +2000 +6000 +3000$' -- fan_env main status
expect "fake applesmc: output column" 0 '^SMC driver: +applesmc' '^1 +Left +2000 +1200 +6000 +3000$' \
    -- with_env T2FAN_SYS="$TEST_TMP/sys/applesmc" fan_env main status
expect "this Mac, without root (reads only)" 0 '^SMC driver:' '^t2-fan.service:' -- "$REPO/t2-fan" status

summary
