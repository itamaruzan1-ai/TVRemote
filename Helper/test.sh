sleep 30; for i in $(seq 1 40); do [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && break; sleep 5; done; sleep 20
J=/data/local/tmp/x.jar
adb shell "echo $(base64 -w0 out/helper.jar) | base64 -d > $J"
adb push out/test.jar /data/local/tmp/t.jar
echo "--- nothing plays"; adb shell "CLASSPATH=$J app_process / TVMedia watch com.android 4000 20000; date +%s%3N"
echo "--- a movie that loads for 8 s"
adb shell 'CLASSPATH=/data/local/tmp/t.jar setsid app_process / FakePlayer > /data/local/tmp/fake.log 2>&1 < /dev/null &'
adb shell "CLASSPATH=$J app_process / TVMedia watch com.android 20000 60000; date +%s%3N; cat /data/local/tmp/fake.log"
echo "--- already playing"; adb shell "date +%s%3N; CLASSPATH=$J app_process / TVMedia watch com.android 4000 20000; date +%s%3N; CLASSPATH=$J app_process / TVMedia get com.android.shell"
true
