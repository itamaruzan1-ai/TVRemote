set -x
sleep 60; for i in $(seq 1 40); do [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && break; sleep 5; done; sleep 20
J=/data/local/tmp/x.jar; H="CLASSPATH=$J setsid app_process / --nice-name=tvremote_hold TVMedia hold > /data/local/tmp/hold.log 2>&1 < /dev/null &"
adb shell "echo $(base64 -w0 out/helper.jar) | base64 -d > $J"
adb push out/test.jar /data/local/tmp/t.jar
adb shell "pidof tvremote_hold || $H echo started"
sleep 5
adb shell 'cat /data/local/tmp/hold.log; pidof tvremote_hold; dumpsys meminfo $(pidof tvremote_hold) | grep "TOTAL"'
adb shell "pidof tvremote_hold && echo ALREADY"
echo "--- sleep"; adb shell 'input keyevent 26'; sleep 8
adb shell 'dumpsys power | grep -E "mWakefulness=|tvremote|mWakeLockSummary|mHoldingWakeLockSuspendBlocker"; dumpsys wifi | grep -i tvremote | head'
sleep 60; adb shell 'dumpsys power | grep -E "mWakefulness=|tvremote"; top -b -n1 -p $(pidof tvremote_hold) | tail -1'
echo "--- wake"; adb shell 'input keyevent 224'; sleep 3; adb shell 'dumpsys power | grep mWakefulness='
adb shell 'CLASSPATH=/data/local/tmp/t.jar setsid app_process / FakePlayer > /data/local/tmp/fake.log 2>&1 < /dev/null &'; sleep 10
adb shell 'CLASSPATH=/data/local/tmp/x.jar app_process / TVMedia get com.android.shell; CLASSPATH=/data/local/tmp/x.jar app_process / TVMedia seek com.android.shell 600000; sleep 1; cat /data/local/tmp/fake.log'
adb shell 'kill $(pidof tvremote_hold); sleep 1; dumpsys power | grep -c tvremote; pidof tvremote_hold || echo GONE'
true
