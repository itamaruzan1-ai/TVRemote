set -x
sleep 60; for i in $(seq 1 40); do [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && break; sleep 5; done; sleep 20
adb push out/helper.jar /data/local/tmp/h.jar; adb push out/test.jar /data/local/tmp/t.jar
adb shell 'getprop ro.build.version.release; settings get global low_power_standby_enabled; settings get global wifi_sleep_policy'
adb shell 'CLASSPATH=/data/local/tmp/t.jar nohup app_process / FakePlayer > /data/local/tmp/fake.log 2>&1 &' 
sleep 12
adb shell 'cat /data/local/tmp/fake.log; dumpsys media_session | grep -A25 "com.android.shell"; cat /proc/uptime'
adb shell 'time CLASSPATH=/data/local/tmp/h.jar app_process / TVMedia get com.android.shell'
adb shell 'CLASSPATH=/data/local/tmp/h.jar app_process / TVMedia seek com.android.shell 600000'
sleep 2
adb shell 'cat /data/local/tmp/fake.log; dumpsys media_session | grep "state=PlaybackState"; CLASSPATH=/data/local/tmp/h.jar app_process / TVMedia get com.android.shell'
adb shell 'rm -f /data/local/tmp/x.jar; echo '$(base64 -w0 out/helper.jar)' | base64 -d > /data/local/tmp/x.jar; CLASSPATH=/data/local/tmp/x.jar app_process / TVMedia get com.android.shell'
adb shell 'settings put global low_power_standby_enabled 0; settings get global low_power_standby_enabled; dumpsys power | grep -i -A8 "low power standby" | head -20'
true
