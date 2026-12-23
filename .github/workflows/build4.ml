name: Build APK
on: [push, workflow_dispatch]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-java@v4
        with:
          distribution: temurin
          java-version: '17'
      - name: Create project files
        run: |
          mkdir -p app/src/main/java/com/example/nrelocal
          cat > settings.gradle <<'EOF'
          pluginManagement { repositories { google(); mavenCentral(); gradlePluginPortal() } }
          dependencyResolutionManagement { repositories { google(); mavenCentral() } }
          rootProject.name = "SolarMonitor"
          include ':app'
          EOF
          cat > build.gradle <<'EOF'
          plugins { id 'com.android.application' version '8.5.2' apply false }
          EOF
          cat > app/build.gradle <<'EOF'
          plugins { id 'com.android.application' }
          android {
              namespace 'com.example.nrelocal'
              compileSdk 34
              defaultConfig {
                  applicationId 'com.example.nrelocal'
                  minSdk 26
                  targetSdk 34
                  versionCode 11
                  versionName '9.0'
              }
          }
          EOF
          cat > app/src/main/AndroidManifest.xml <<'EOF'
          <?xml version="1.0" encoding="utf-8"?>
          <manifest xmlns:android="http://schemas.android.com/apk/res/android">
              <uses-permission android:name="android.permission.INTERNET"/>
              <uses-permission android:name="android.permission.ACCESS_WIFI_STATE"/>
              <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>
              <uses-permission android:name="android.permission.VIBRATE"/>
              <application android:label="Solar Monitor" android:usesCleartextTraffic="true">
                  <activity android:name=".MainActivity" android:exported="true">
                      <intent-filter>
                          <action android:name="android.intent.action.MAIN"/>
                          <category android:name="android.intent.category.LAUNCHER"/>
                      </intent-filter>
                  </activity>
              </application>
          </manifest>
          EOF
          cat > app/src/main/java/com/example/nrelocal/MainActivity.java <<'EOF'
          package com.example.nrelocal;
          import android.app.Activity;
          import android.content.Context;
          import android.graphics.Color;
          import android.graphics.Typeface;
          import android.graphics.drawable.GradientDrawable;
          import android.media.AudioManager;
          import android.media.ToneGenerator;
          import android.net.wifi.WifiManager;
          import android.os.Bundle;
          import android.os.Vibrator;
          import android.view.Gravity;
          import android.view.View;
          import android.widget.*;
          import java.io.*;
          import java.net.*;
          import java.util.*;
          public class MainActivity extends Activity {
              TextView status, banner;
              LinearLayout bannerBox, notifList;
              ScrollView dashScroll, notifScroll;
              Button tabDash, tabNotif;
              TextView lcdLoad, lcdPv, lcdWapda, lcdLoadA;
              View sideBar;
              TextView[] big = new TextView[8];
              TextView[] small = new TextView[8];
              ProgressBar[] bars = new ProgressBar[3];
              Button btnAlarm, btnSnooze, btnKeep;
              boolean alarmOn = true, keepNotify = false;
              long snoozeUntil = 0, lastAlarmAt = 0;
              int lastLevel = 0;
              ArrayList<String> notifs = new ArrayList<>();
              boolean prevWapdaOk = true, firstReading = true;
              boolean pvWasHigh = false, pvLowNotified = false;
              boolean tempWarn = false, tempCrit = false;
              boolean battLow = false, overload = false, outBad = false, gridBad = false;
              int tid = 1;
              String loggerIp = "192.168.100.35";
              Socket socket; InputStream in; OutputStream out;
              int lastFc;
              protected void onCreate(Bundle b){
                  super.onCreate(b);
                  LinearLayout main = new LinearLayout(this);
                  main.setOrientation(LinearLayout.VERTICAL);
                  main.setBackgroundColor(Color.parseColor("#EEF1F3"));
                  LinearLayout tabs = new LinearLayout(this);
                  tabs.setOrientation(LinearLayout.HORIZONTAL);
                  tabs.setPadding(24,24,24,0);
                  tabDash = tabButton("🏠 Dashboard");
                  tabNotif = tabButton("🔔 Notifications (0)");
                  tabDash.setOnClickListener(v -> showTab(true));
                  tabNotif.setOnClickListener(v -> showTab(false));
                  tabs.addView(tabDash); tabs.addView(tabNotif);
                  main.addView(tabs);
                  dashScroll = new ScrollView(this);
                  LinearLayout root = new LinearLayout(this);
                  root.setOrientation(LinearLayout.VERTICAL);
                  root.setPadding(30,20,30,30);
                  dashScroll.addView(root);
                  TextView title = new TextView(this);
                  title.setText("SOLAR MONITOR");
                  title.setTextSize(24); title.setTypeface(null, Typeface.BOLD);
                  title.setTextColor(Color.parseColor("#1F2937"));
                  title.setGravity(Gravity.CENTER);
                  root.addView(title);
                  status = new TextView(this);
                  status.setText("Connecting...");
                  status.setTextSize(14);
                  status.setTextColor(Color.parseColor("#6B7280"));
                  status.setGravity(Gravity.CENTER);
                  status.setPadding(0,4,0,18);
                  root.addView(status);
                  LinearLayout lcd = new LinearLayout(this);
                  lcd.setOrientation(LinearLayout.HORIZONTAL);
                  lcd.setPadding(36,30,36,30);
                  GradientDrawable lcdBg = new GradientDrawable();
                  lcdBg.setColor(Color.parseColor("#D9DEDF"));
                  lcdBg.setCornerRadius(40);
                  lcdBg.setStroke(4, Color.parseColor("#9CA3AF"));
                  lcd.setBackground(lcdBg);
                  LinearLayout.LayoutParams llp = new LinearLayout.LayoutParams(
                      LinearLayout.LayoutParams.MATCH_PARENT,
                      LinearLayout.LayoutParams.WRAP_CONTENT);
                  llp.setMargins(0,0,0,24);
                  lcd.setLayoutParams(llp);
                  sideBar = new View(this);
                  sideBar.setBackgroundColor(Color.parseColor("#22C55E"));
                  LinearLayout.LayoutParams sbp = new LinearLayout.LayoutParams(26,
                      LinearLayout.LayoutParams.MATCH_PARENT);
                  sbp.setMargins(0,0,30,0);
                  sideBar.setLayoutParams(sbp);
                  lcd.addView(sideBar);
                  LinearLayout lcdCol = new LinearLayout(this);
                  lcdCol.setOrientation(LinearLayout.VERTICAL);
                  lcdCol.setLayoutParams(new LinearLayout.LayoutParams(0,
                      LinearLayout.LayoutParams.WRAP_CONTENT, 1));
                  lcdCol.addView(lcdLabel("LOAD  🏠"));
                  lcdLoad = lcdValue(56);
                  lcdCol.addView(lcdLoad);
                  lcdLoadA = new TextView(this);
                  lcdLoadA.setText("-- A");
                  lcdLoadA.setTextSize(22); lcdLoadA.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
                  lcdLoadA.setTextColor(Color.parseColor("#374151"));
                  lcdCol.addView(lcdLoadA);
                  lcdCol.addView(lcdLabel("PV  ☀"));
                  lcdPv = lcdValue(44);
                  lcdCol.addView(lcdPv);
                  lcdCol.addView(lcdLabel("WAPDA  ⚡"));
                  lcdWapda = lcdValue(44);
                  lcdCol.addView(lcdWapda);
                  lcd.addView(lcdCol);
                  root.addView(lcd);
                  bannerBox = new LinearLayout(this);
                  bannerBox.setOrientation(LinearLayout.VERTICAL);
                  bannerBox.setPadding(36,26,36,26);
                  LinearLayout.LayoutParams blp = new LinearLayout.LayoutParams(
                      LinearLayout.LayoutParams.MATCH_PARENT,
                      LinearLayout.LayoutParams.WRAP_CONTENT);
                  blp.setMargins(0,0,0,24);
                  bannerBox.setLayoutParams(blp);
                  banner = new TextView(this);
                  banner.setText("Wait karen...");
                  banner.setTextSize(19); banner.setTypeface(null, Typeface.BOLD);
                  banner.setTextColor(Color.WHITE);
                  bannerBox.addView(banner);
                  setBannerColor("#6B7280");
                  root.addView(bannerBox);
                  String[] names = {"☀ PV", "⚡ WAPDA", "🏠 LOAD W", "🔌 LOAD A",
                                    "🔋 BATTERY", "🔌 OUTPUT", "🌡 TEMP", "⚙ MODE"};
                  String[] colors = {"#D97706", "#0284C7", "#059669", "#DB2777",
                                     "#7C3AED", "#DB2777", "#E11D48", "#475569"};
                  for(int r=0;r<4;r++){
                      LinearLayout row = new LinearLayout(this);
                      row.setOrientation(LinearLayout.HORIZONTAL);
                      row.addView(card(r*2, names[r*2], colors[r*2]));
                      row.addView(card(r*2+1, names[r*2+1], colors[r*2+1]));
                      root.addView(row);
                  }
                  btnAlarm = makeButton("🔔 Alarm: ON");
                  btnAlarm.setOnClickListener(v -> {
                      alarmOn = !alarmOn;
                      btnAlarm.setText(alarmOn ? "🔔 Alarm: ON" : "🔕 Alarm: OFF");
                  });
                  root.addView(btnAlarm);
                  btnSnooze = makeButton("😴 Snooze 30 min");
                  btnSnooze.setOnClickListener(v -> {
                      snoozeUntil = System.currentTimeMillis() + 30*60*1000L;
                      btnSnooze.setText("😴 Snoozed 30 min");
                  });
                  root.addView(btnSnooze);
                  btnKeep = makeButton("🔁 Keep Notify 10 min: OFF");
                  btnKeep.setOnClickListener(v -> {
                      keepNotify = !keepNotify;
                      btnKeep.setText(keepNotify ? "🔁 Keep Notify 10 min: ON" : "🔁 Keep Notify 10 min: OFF");
                  });
                  root.addView(btnKeep);
                  Button btnTest = makeButton("🔊 Test Alarm (2 beep)");
                  btnTest.setOnClickListener(v -> beep(2));
                  root.addView(btnTest);
                  main.addView(dashScroll);
                  notifScroll = new ScrollView(this);
                  LinearLayout nroot = new LinearLayout(this);
                  nroot.setOrientation(LinearLayout.VERTICAL);
                  nroot.setPadding(30,20,30,30);
                  notifScroll.addView(nroot);
                  TextView legend = new TextView(this);
                  legend.setText("🔴 Critical   🟠 PV low   🟡 Warning\n🟢 Theek ho gaya   🟣 Battery   🔵 Voltage");
                  legend.setTextColor(Color.parseColor("#374151"));
                  legend.setTextSize(15);
                  legend.setPadding(6,0,6,20);
                  nroot.addView(legend);
                  Button btnClearAll = makeButton("🗑 Clear All Notifications");
                  btnClearAll.setOnClickListener(v -> { notifs.clear(); renderNotifs(); });
                  nroot.addView(btnClearAll);
                  notifList = new LinearLayout(this);
                  notifList.setOrientation(LinearLayout.VERTICAL);
                  nroot.addView(notifList);
                  notifScroll.setVisibility(View.GONE);
                  main.addView(notifScroll);
                  setContentView(main);
                  showTab(true);
                  addNotif("ℹ App start ho gayi");
                  new Thread(this::runLoop).start();
              }
              TextView lcdLabel(String t){
                  TextView v = new TextView(this);
                  v.setText(t); v.setTextSize(15);
                  v.setTypeface(null, Typeface.BOLD);
                  v.setTextColor(Color.parseColor("#4B5563"));
                  v.setPadding(0,14,0,0);
                  return v;
              }
              TextView lcdValue(int size){
                  TextView v = new TextView(this);
                  v.setText("-- W"); v.setTextSize(size);
                  v.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
                  v.setTextColor(Color.parseColor("#111827"));
                  return v;
              }
              Button tabButton(String t){
                  Button btn = new Button(this);
                  btn.setText(t); btn.setTextSize(16);
                  LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, 120, 1);
                  lp.setMargins(6,0,6,0);
                  btn.setLayoutParams(lp);
                  return btn;
              }
              void showTab(boolean dash){
                  dashScroll.setVisibility(dash ? View.VISIBLE : View.GONE);
                  notifScroll.setVisibility(dash ? View.GONE : View.VISIBLE);
                  setTabColor(tabDash, dash);
                  setTabColor(tabNotif, !dash);
              }
              void setTabColor(Button btn, boolean active){
                  GradientDrawable bg = new GradientDrawable();
                  bg.setColor(Color.parseColor(active ? "#0F766E" : "#D1D5DB"));
                  bg.setCornerRadius(24);
                  btn.setBackground(bg);
                  btn.setTextColor(active ? Color.WHITE : Color.parseColor("#1F2937"));
              }
              void addNotif(String msg){
                  String time = new java.text.SimpleDateFormat("dd MMM  hh:mm:ss a").format(new Date());
                  notifs.add(0, time + "\n" + msg);
                  runOnUiThread(this::renderNotifs);
              }
              String[] notifColors(String msg){
                  if(msg.contains("Wapda fail") || msg.contains("OVERLOAD") ||
                     msg.contains("CRITICAL") || msg.contains("2kW"))
                      return new String[]{"#FEE2E2", "#EF4444"};
                  if(msg.contains("PV 500W"))
                      return new String[]{"#FFEDD5", "#F97316"};
                  if(msg.contains("1kW") || msg.contains("Temperature zyada"))
                      return new String[]{"#FEF9C3", "#EAB308"};
                  if(msg.contains("wapis") || msg.contains("connect ho gaya"))
                      return new String[]{"#DCFCE7", "#22C55E"};
                  if(msg.contains("Battery low"))
                      return new String[]{"#EDE9FE", "#8B5CF6"};
                  if(msg.contains("voltage kharab"))
                      return new String[]{"#DBEAFE", "#3B82F6"};
                  if(msg.contains("connection toot"))
                      return new String[]{"#FAE8FF", "#D946EF"};
                  return new String[]{"#FFFFFF", "#9CA3AF"};
              }
              void renderNotifs(){
                  tabNotif.setText("🔔 Notifications (" + notifs.size() + ")");
                  notifList.removeAllViews();
                  if(notifs.isEmpty()){
                      TextView t = new TextView(this);
                      t.setText("Koi notification nahi hai");
                      t.setTextColor(Color.parseColor("#6B7280"));
                      t.setTextSize(16); t.setPadding(10,30,10,10);
                      notifList.addView(t);
                      return;
                  }
                  for(int i=0;i<notifs.size();i++){
                      final int idx = i;
                      String[] col = notifColors(notifs.get(i));
                      LinearLayout row = new LinearLayout(this);
                      row.setOrientation(LinearLayout.HORIZONTAL);
                      row.setPadding(30,24,20,24);
                      GradientDrawable bg = new GradientDrawable();
                      bg.setColor(Color.parseColor(col[0]));
                      bg.setCornerRadius(28);
                      bg.setStroke(5, Color.parseColor(col[1]));
                      row.setBackground(bg);
                      LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                          LinearLayout.LayoutParams.MATCH_PARENT,
                          LinearLayout.LayoutParams.WRAP_CONTENT);
                      lp.setMargins(0,0,0,18);
                      row.setLayoutParams(lp);
                      View stripe = new View(this);
                      stripe.setBackgroundColor(Color.parseColor(col[1]));
                      LinearLayout.LayoutParams slp = new LinearLayout.LayoutParams(14,
                          LinearLayout.LayoutParams.MATCH_PARENT);
                      slp.setMargins(0,0,24,0);
                      stripe.setLayoutParams(slp);
                      row.addView(stripe);
                      TextView t = new TextView(this);
                      t.setText(notifs.get(i));
                      t.setTextColor(Color.parseColor("#111827")); t.setTextSize(16);
                      t.setLayoutParams(new LinearLayout.LayoutParams(0,
                          LinearLayout.LayoutParams.WRAP_CONTENT, 1));
                      row.addView(t);
                      Button x = new Button(this);
                      x.setText("✕"); x.setTextColor(Color.WHITE);
                      GradientDrawable xbg = new GradientDrawable();
                      xbg.setColor(Color.parseColor("#DC2626"));
                      xbg.setCornerRadius(20);
                      x.setBackground(xbg);
                      x.setLayoutParams(new LinearLayout.LayoutParams(110,110));
                      x.setOnClickListener(v -> { notifs.remove(idx); renderNotifs(); });
                      row.addView(x);
                      notifList.addView(row);
                  }
              }
              Button makeButton(String t){
                  Button btn = new Button(this);
                  btn.setText(t); btn.setTextSize(16);
                  btn.setTextColor(Color.parseColor("#1F2937"));
                  GradientDrawable bg = new GradientDrawable();
                  bg.setColor(Color.WHITE);
                  bg.setCornerRadius(28);
                  bg.setStroke(3, Color.parseColor("#D1D5DB"));
                  btn.setBackground(bg);
                  LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                      LinearLayout.LayoutParams.MATCH_PARENT, 125);
                  lp.setMargins(0,0,0,18);
                  btn.setLayoutParams(lp);
                  return btn;
              }
              void setBannerColor(String color){
                  GradientDrawable bg = new GradientDrawable();
                  bg.setColor(Color.parseColor(color));
                  bg.setCornerRadius(36);
                  bannerBox.setBackground(bg);
              }
              LinearLayout card(int i, String name, String color){
                  LinearLayout c = new LinearLayout(this);
                  c.setOrientation(LinearLayout.VERTICAL);
                  c.setPadding(30,24,30,24);
                  GradientDrawable bg = new GradientDrawable();
                  bg.setColor(Color.parseColor("#E5E9EA"));
                  bg.setCornerRadius(32);
                  bg.setStroke(3, Color.parseColor(color));
                  c.setBackground(bg);
                  LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0,
                      LinearLayout.LayoutParams.WRAP_CONTENT, 1);
                  lp.setMargins(8,0,8,20);
                  c.setLayoutParams(lp);
                  TextView t = new TextView(this);
                  t.setText(name); t.setTextSize(14);
                  t.setTypeface(null, Typeface.BOLD);
                  t.setTextColor(Color.parseColor(color));
                  c.addView(t);
                  big[i] = new TextView(this);
                  big[i].setText("--"); big[i].setTextSize(29);
                  big[i].setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
                  big[i].setTextColor(Color.parseColor("#111827"));
                  c.addView(big[i]);
                  small[i] = new TextView(this);
                  small[i].setText(""); small[i].setTextSize(14);
                  small[i].setTextColor(Color.parseColor("#4B5563"));
                  c.addView(small[i]);
                  if(i < 3){
                      bars[i] = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
                      bars[i].setMax(6200);
                      bars[i].setProgress(0);
                      c.addView(bars[i]);
                  }
                  return c;
              }
              void setCard(int i, String b, String sm){
                  runOnUiThread(() -> { big[i].setText(b); small[i].setText(sm); });
              }
              void setBar(int i, double w){
                  runOnUiThread(() -> bars[i].setProgress((int)Math.min(6200, Math.max(0, w))));
              }
              void setStatus(String t){ runOnUiThread(() -> status.setText(t)); }
              void setBanner(String t, String color){
                  runOnUiThread(() -> { banner.setText(t); setBannerColor(color); });
              }
              void beep(int times){
                  if(!alarmOn || System.currentTimeMillis() < snoozeUntil) return;
                  new Thread(() -> {
                      try{
                          Vibrator vib = (Vibrator)getSystemService(Context.VIBRATOR_SERVICE);
                          ToneGenerator tg = new ToneGenerator(AudioManager.STREAM_ALARM, 100);
                          for(int i=0;i<times;i++){
                              tg.startTone(ToneGenerator.TONE_CDMA_ALERT_CALL_GUARD, 600);
                              if(vib != null) vib.vibrate(400);
                              Thread.sleep(900);
                          }
                          tg.release();
                      }catch(Exception ignored){}
                  }).start();
              }
              void checkAlarm(double loadW, double pvW){
                  int level = 0;
                  if(loadW > pvW && loadW > 2000) level = 2;
                  else if(loadW > pvW && loadW > 1000) level = 1;
                  long now = System.currentTimeMillis();
                  boolean due = level > lastLevel ||
                      (keepNotify && level > 0 && now - lastAlarmAt > 10*60*1000L);
                  if(level > 0 && due){
                      beep(level);
                      lastAlarmAt = now;
                      if(level > lastLevel)
                          addNotif((level==2 ? "🔴 Load 2kW se zyada: " : "🟡 Load 1kW se zyada: ")
                              + Math.round(loadW) + " W, PV " + Math.round(pvW) + " W");
                  }
                  lastLevel = level;
              }
              void checkCritical(double gridV, double pvW, double pvV, double temp,
                                 double battPct, double loadW, double outV){
                  boolean wapdaOk = gridV > 50;
                  if(!firstReading && prevWapdaOk && !wapdaOk){
                      addNotif("⚡❌ Wapda fail ho gayi hai");
                      beep(2);
                  }
                  if(!firstReading && !prevWapdaOk && wapdaOk){
                      addNotif("⚡✅ Wapda wapis aa gayi: " + gridV + " V");
                      beep(1);
                  }
                  prevWapdaOk = wapdaOk;
                  if(wapdaOk && (gridV < 180 || gridV > 260)){
                      if(!gridBad){ addNotif("⚠ Wapda voltage kharab hai: " + gridV + " V"); beep(2); }
                      gridBad = true;
                  } else gridBad = false;
                  if(pvW > 600){ pvWasHigh = true; pvLowNotified = false; }
                  if(pvWasHigh && pvW < 500 && pvV > 80 && !pvLowNotified){
                      addNotif("☀⬇ PV 500W se neeche gir gaya: " + Math.round(pvW) + " W");
                      beep(1);
                      pvLowNotified = true;
                  }
                  if(temp >= 75){
                      if(!tempCrit){ addNotif("🌡🔴 CRITICAL temperature: " + Math.round(temp) + " °C"); beep(3); }
                      tempCrit = true;
                  } else tempCrit = false;
                  if(temp >= 65 && temp < 75){
                      if(!tempWarn) addNotif("🌡🟡 Temperature zyada hai: " + Math.round(temp) + " °C");
                      tempWarn = true;
                  } else if(temp < 60) tempWarn = false;
                  if(battPct <= 20){
                      if(!battLow){ addNotif("🔋⬇ Battery low hai: " + Math.round(battPct) + "%"); beep(2); }
                      battLow = true;
                  } else if(battPct > 30) battLow = false;
                  if(loadW > 5500){
                      if(!overload){ addNotif("🔴 OVERLOAD: " + Math.round(loadW) + " W"); beep(3); }
                      overload = true;
                  } else overload = false;
                  if(outV < 200 || outV > 250){
                      if(!outBad){ addNotif("🔌⚠ Output voltage kharab: " + outV + " V"); beep(2); }
                      outBad = true;
                  } else outBad = false;
                  firstReading = false;
              }
              String phoneIp(){
                  WifiManager wm = (WifiManager)getApplicationContext().getSystemService(Context.WIFI_SERVICE);
                  int ip = wm.getConnectionInfo().getIpAddress();
                  return (ip&0xff)+"."+((ip>>8)&0xff)+"."+((ip>>16)&0xff)+"."+((ip>>24)&0xff);
              }
              int crc(byte[] d){
                  int c = 0;
                  for(byte x : d){ c ^= (x & 0xff) << 8;
                      for(int i=0;i<8;i++) c = ((c & 0x8000)!=0) ? ((c<<1)^0x1021)&0xffff : (c<<1)&0xffff; }
                  return c;
              }
              byte[] withCrc(String content){
                  byte[] c = content.getBytes(); int v = crc(c);
                  int hi = (v>>8)&0xff, lo = v&0xff;
                  if(hi==0x28||hi==0x0a||hi==0x0d) hi++;
                  if(lo==0x28||lo==0x0a||lo==0x0d) lo++;
                  byte[] r = new byte[c.length+3];
                  System.arraycopy(c,0,r,0,c.length);
                  r[c.length]=(byte)hi; r[c.length+1]=(byte)lo; r[c.length+2]='\r';
                  return r;
              }
              byte[] frame(int devcode, int addr, int fc, byte[] payload){
                  int total = 8 + payload.length;
                  byte[] r = new byte[total];
                  r[0]=(byte)(tid>>8); r[1]=(byte)tid; tid++;
                  r[2]=(byte)(devcode>>8); r[3]=(byte)devcode;
                  int wl = total - 6; r[4]=(byte)(wl>>8); r[5]=(byte)wl;
                  r[6]=(byte)addr; r[7]=(byte)fc;
                  System.arraycopy(payload,0,r,8,payload.length);
                  return r;
              }
              void sendHeartbeat() throws Exception {
                  Calendar cal = Calendar.getInstance(TimeZone.getTimeZone("UTC"));
                  byte[] p = new byte[8];
                  p[0]=(byte)(cal.get(Calendar.YEAR)-2000); p[1]=(byte)(cal.get(Calendar.MONTH)+1);
                  p[2]=(byte)cal.get(Calendar.DAY_OF_MONTH); p[3]=(byte)cal.get(Calendar.HOUR_OF_DAY);
                  p[4]=(byte)cal.get(Calendar.MINUTE); p[5]=(byte)cal.get(Calendar.SECOND);
                  p[6]=0; p[7]=60;
                  out.write(frame(0,1,1,p)); out.flush();
              }
              byte[] readExact(int n) throws Exception {
                  byte[] r = new byte[n]; int got = 0;
                  while(got < n){ int k = in.read(r,got,n-got); if(k<0) throw new EOFException("closed"); got += k; }
                  return r;
              }
              byte[] readFrame() throws Exception {
                  byte[] h = readExact(8);
                  int wl = ((h[4]&0xff)<<8)|(h[5]&0xff);
                  lastFc = h[7]&0xff;
                  int plen = wl + 6 - 8;
                  return plen > 0 ? readExact(plen) : new byte[0];
              }
              String query(String cmd) throws Exception {
                  out.write(frame(2452,255,4,withCrc(cmd))); out.flush();
                  socket.setSoTimeout(5000);
                  while(true){
                      byte[] p = readFrame();
                      if(lastFc == 4) return new String(p);
                  }
              }
              String clean(String r){
                  String t = r.replaceAll("[^\\x20-\\x7E]"," ").trim();
                  if(t.startsWith("(")) t = t.substring(1).trim();
                  return t;
              }
              void connect() throws Exception {
                  String myIp = phoneIp();
                  setStatus("Phone " + myIp + "  •  Calling logger...");
                  ServerSocket server = new ServerSocket();
                  server.setReuseAddress(true);
                  server.bind(new InetSocketAddress(8899));
                  server.setSoTimeout(60000);
                  for(int i=0;i<3;i++){
                      byte[] msg = ("set>server=" + myIp + ":8899;").getBytes();
                      DatagramSocket udp = new DatagramSocket();
                      udp.send(new DatagramPacket(msg,msg.length,InetAddress.getByName(loggerIp),58899));
                      udp.close(); Thread.sleep(1000);
                  }
                  socket = server.accept(); server.close();
                  in = socket.getInputStream(); out = socket.getOutputStream();
                  sendHeartbeat();
                  socket.setSoTimeout(10000);
                  readFrame();
                  addNotif("✅ Inverter se connect ho gaya");
              }
              double num(String[] f, int i){
                  try{ return Double.parseDouble(f[i]); }catch(Exception e){ return 0; }
              }
              void runLoop(){
                  while(true){
                      try{
                          connect();
                          long lastBeat = System.currentTimeMillis();
                          while(true){
                              if(System.currentTimeMillis() - lastBeat > 45000){
                                  sendHeartbeat(); lastBeat = System.currentTimeMillis();
                              }
                              String gs = clean(query("QPIGS"));
                              String mod = clean(query("QMOD"));
                              String[] f = gs.split("\\s+");
                              if(f.length >= 16){
                                  double gridV=num(f,0), gridHz=num(f,1);
                                  double outV=num(f,2), outHz=num(f,3);
                                  double outVA=num(f,4), loadW=num(f,5), loadPct=num(f,6);
                                  double battV=num(f,8), chargeA=num(f,9), battPct=num(f,10);
                                  double temp=num(f,11), pvA=num(f,12), pvV=num(f,13);
                                  double dischargeA=num(f,15);
                                  double pvW = pvV * pvA;
                                  double loadA = outV > 0 ? outVA / outV : 0;
                                  double wapdaW = loadW - pvW + battV*chargeA - battV*dischargeA;
                                  if(wapdaW < 0 || gridV < 50) wapdaW = 0;
                                  String mode = mod.startsWith("L") ? "Line (Wapda)" :
                                                mod.startsWith("B") ? "Battery" :
                                                mod.startsWith("S") ? "Standby" :
                                                mod.startsWith("H") ? "Hybrid / PV" : mod;
                                  setStatus("● LIVE  •  " + mode + "  •  " +
                                      new java.text.SimpleDateFormat("hh:mm:ss a").format(new Date()));
                                  final String aText = String.format(Locale.US, "%.1f A", loadA);
                                  runOnUiThread(() -> {
                                      lcdLoad.setText(Math.round(loadW) + " W");
                                      lcdLoadA.setText(aText + "   •   " + Math.round(loadPct) + "%");
                                      lcdPv.setText(Math.round(pvW) + " W");
                                      lcdWapda.setText(Math.round(wapdaW) + " W");
                                      String sc = loadW > 2000 && loadW > pvW ? "#EF4444" :
                                                  loadW > 1000 && loadW > pvW ? "#EAB308" : "#22C55E";
                                      sideBar.setBackgroundColor(Color.parseColor(sc));
                                  });
                                  if(pvW >= loadW && pvW > 50){
                                      setBanner("☀ PV pura load utha raha hai\nExtra " + Math.round(pvW-loadW) + " W", "#15803D");
                                  } else if(loadW > 2000 && loadW > pvW){
                                      setBanner("🔴 Load 2kW se zyada hai!\nSharing: Wapda " + Math.round(wapdaW) + " W", "#B91C1C");
                                  } else if(loadW > 1000 && loadW > pvW){
                                      setBanner("🟡 Load 1kW se zyada hai\nSharing: Wapda " + Math.round(wapdaW) + " W", "#B45309");
                                  } else if(pvW > 50){
                                      setBanner("⚡ Sharing mode\nPV " + Math.round(pvW) + " W  •  Wapda " + Math.round(wapdaW) + " W", "#1D4ED8");
                                  } else {
                                      setBanner("🌙 PV band hai, load Wapda pe hai\nWapda " + Math.round(wapdaW) + " W", "#475569");
                                  }
                                  checkAlarm(loadW, pvW);
                                  checkCritical(gridV, pvW, pvV, temp, battPct, loadW, outV);
                                  setCard(0, Math.round(pvW) + " W", pvV + " V • " + pvA + " A");
                                  setCard(1, Math.round(wapdaW) + " W", gridV + " V • " + gridHz + " Hz");
                                  setCard(2, Math.round(loadW) + " W",
                                      Math.round(loadPct) + "% • " + Math.round(outVA) + " VA");
                                  setCard(3, aText, outV + " V • " + outHz + " Hz");
                                  setCard(4, battV + " V",
                                      Math.round(battPct) + "% • Ch " + chargeA + "A • Dis " + dischargeA + "A");
                                  setCard(5, outV + " V", outHz + " Hz • " + Math.round(outVA) + " VA");
                                  setCard(6, Math.round(temp) + " °C", temp >= 75 ? "CRITICAL" : temp >= 65 ? "Zyada hai" : "Normal");
                                  setCard(7, mode, "Inverter mode");
                                  setBar(0, pvW); setBar(1, wapdaW); setBar(2, loadW);
                              }
                              Thread.sleep(3000);
                          }
                      }catch(Exception e){
                          setStatus("Disconnected, retrying...");
                          setBanner("Connection toota, dobara try ho raha hai...", "#475569");
                          addNotif("❌ Inverter se connection toot gaya");
                          try{ Thread.sleep(5000); }catch(Exception ignored){}
                      }
                  }
              }
          }
          EOF
      - name: Build APK
        run: |
          export ANDROID_HOME=$ANDROID_SDK_ROOT
          yes | $ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager "platforms;android-34" "build-tools;34.0.0" || true
          gradle wrapper --gradle-version 8.7
          ./gradlew assembleDebug
      - uses: actions/upload-artifact@v4
        with:
          name: SolarMonitor-APK
          path: app/build/outputs/apk/debug/app-debug.apk
