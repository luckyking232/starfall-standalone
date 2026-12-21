package cn.starfall.gacha.local;

import android.content.Context;
import android.content.Intent;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.net.ConnectivityManager;
import android.os.Bundle;
import android.view.Gravity;
import android.widget.*;
import org.json.JSONObject;
import org.json.JSONException;

import java.io.*;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.util.UUID;

/** User-visible, one-shot import. Only the in-process XL login callbacks can start a query. */
public final class MainActivity extends ImportPanel {
    static final String HOST = "appassets.androidplatform.net";
    static volatile String session = "";
    static volatile JSONObject login = new JSONObject();
    private static volatile MainActivity current;
    private static final int INK = 0xff191918, ACCENT = 0xffe7f954, TEXT = 0xfffbf9f3, SOFT = 0xffc5c2bf;
    private static final int RULE = 0xff625d54, GOLD = 0xfff2cb87;
    private String request;
    private File dir;
    private TextView status;
    private CheckBox consent;
    private Button start;
    private RadioGroup choices;
    private boolean hasBili;
    private volatile boolean closed, querying;
    private volatile Thread worker;
    private volatile Socket connection;
    private static final ThreadLocal<MainActivity> owner = new ThreadLocal<>();

    static JSONObject object(Object... kv) {
        JSONObject result = new JSONObject();
        try {
            for(int i=0; i<kv.length; i+=2) result.put((String)kv[i],kv[i+1]);
        } catch (JSONException e) { throw new IllegalArgumentException(); }
        return result;
    }
    static void phase(String phase, String message) {
        login = object("phase",phase,"message",message,"id",session);
        MainActivity a = current;
        if (a != null) a.runOnUiThread(() -> {
            if (current==a && !a.closed) {
                a.status.setText(message);
                a.controls(!phase.equals("opening") && !phase.equals("waiting") && !phase.equals("querying"));
            }
        });
    }
    static void failLogin(String code) {
        String msg;
        switch (code == null ? "" : code) {
            case "BILI_APP_NOT_FOUND": msg="请先安装并登录哔哩哔哩客户端。"; break;
            case "BILI_CONFIG_MISSING": msg="此构建未配置 B 服授权。"; break;
            case "ACTOR_NOT_FOUND": msg="当前账号没有角色，请核对登录渠道。"; break;
            case "ENTER_REJECTED": msg="游戏服务未接受本次登录，请重新授权。"; break;
            case "AUTH_REJECTED": msg="登录凭据未通过游戏验证，请重新授权。"; break;
            case "CREDENTIAL_EXPIRED": msg="本次登录已过期，请重新授权。"; break;
            case "SERVER_MAINTENANCE": msg="游戏服务正在维护，请稍后重试。"; break;
            case "INVALID_FRAME": msg="游戏回包长度异常，未能读取角色数据。"; break;
            case "READ_FAILED": msg="已登录，游戏服务未能返回完整进度。"; break;
            case "INVALID_SNAPSHOT": msg="角色数据不完整或身份不一致，未导入。"; break;
            case "STORAGE_ERROR": msg="无法暂存进度，请检查设备空间。"; break;
            default: msg="授权或读取未完成。请检查网络、渠道与服务状态后重试。";
        }
        phase("error",msg);
    }

    private String readRequest() throws IOException {
        File f=new File(dir,"import.request");
        if (f.length()<1 || f.length()>48) throw new IOException();
        String line;
        try (BufferedReader in=new BufferedReader(new InputStreamReader(new FileInputStream(f),StandardCharsets.US_ASCII))) {
            line=in.readLine();
        }
        if (line==null || !line.matches("[0-9]{9,12}-[0-9]{1,10}")) throw new IOException();
        long age=System.currentTimeMillis()/1000 - Long.parseLong(line.split("-")[0]);
        if (age < -5 || age>600) throw new IOException();
        return line;
    }

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        if (getExternalFilesDir(null)==null || current!=null) {
            finish();
            return;
        }
        dir=new File(getExternalFilesDir(null),"StarfallStandalone");
        try { request=readRequest(); } catch(IOException e) { finish();return; }
        current=this;
        try { BiliAuthClient.config(this);hasBili=true; } catch(Exception ignored) { hasBili=false; }
        draw();
        phase("ready", "确认授权后才会打开登录页。");
    }

    private int dp(int v) { return Math.round(v*getResources().getDisplayMetrics().density); }
    private GradientDrawable box(int fill,int line) {
        GradientDrawable d=new GradientDrawable();
        d.setColor(fill);d.setStroke(dp(1),line);
        return d;
    }
    private TextView label(LinearLayout parent,String text,int sp,int color) {
        TextView v=new TextView(this);v.setText(text);v.setTextColor(color);v.setTextSize(sp);
        v.setPadding(0,dp(3),0,dp(4));parent.addView(v);return v;
    }
    private LinearLayout panel() {
        LinearLayout v=new LinearLayout(this); v.setOrientation(LinearLayout.VERTICAL); return v;
    }
    private LinearLayout.LayoutParams equal() {
        return new LinearLayout.LayoutParams(0,LinearLayout.LayoutParams.WRAP_CONTENT,1);
    }
    private void draw() {
        ScrollView scroll=new ScrollView(this);
        scroll.setFillViewport(true);
        int width=getResources().getConfiguration().screenWidthDp;
        boolean wide=width>600;
        LinearLayout holder=panel();
        holder.setGravity(Gravity.CENTER);
        holder.setPadding(dp(12),dp(15),dp(12),dp(15));
        LinearLayout page=panel();
        int gap=dp(wide ? 34 : 16);
        page.setPadding(gap,dp(22),gap,dp(24));
        GradientDrawable backdrop=new GradientDrawable(GradientDrawable.Orientation.TL_BR,
                new int[]{0xff282623,0xff151516,0xff241f1e});
        page.setBackground(backdrop);
        holder.addView(page,Math.min(dp(830),dp(Math.max(280,width-24))),-2);
        LinearLayout top=panel();top.setOrientation(LinearLayout.HORIZONTAL);top.setGravity(Gravity.CENTER_VERTICAL);
        TextView title=label(top,"在线导入",24,TEXT);
        title.setTypeface(Typeface.SERIF,Typeface.BOLD);
        title.setLetterSpacing(.1f);
        title.setLayoutParams(equal());
        Button back = new Button(this);back.setText("返回存档");back.setTextColor(TEXT);
        back.setBackground(box(INK,RULE));back.setOnClickListener(v->cancel());top.addView(back,dp(118),dp(42));
        page.addView(top);
        android.view.View rule=new android.view.View(this);
        rule.setBackgroundColor(RULE);page.addView(rule,-1,dp(1));
        label(page,"选择登录渠道",16,GOLD).setPadding(0,dp(14),0,dp(8));
        choices=new RadioGroup(this);
        choices.setOrientation(wide ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL);
        String[] titles={"官服登录","TapTap 授权",hasBili?"B 服授权":"B 服 · 未配置"};
        for (int i=0;i<3;i++) {
            RadioButton option = new RadioButton(this);option.setId(101+i);
            option.setText(titles[i]);option.setTextSize(15);
            option.setEnabled(i<2 || hasBili);
            option.setTextColor(option.isEnabled()?TEXT:0xff878580);
            option.setOnCheckedChangeListener((v,selected)->{
                v.setTextColor(selected?ACCENT:TEXT);
                v.setBackgroundColor(selected?0xff37362b:0x00000000);
            });
            option.setButtonTintList(android.content.res.ColorStateList.valueOf(ACCENT));
            RadioGroup.LayoutParams lp=new RadioGroup.LayoutParams(wide?0:-1,dp(48),wide?1:0);
            choices.addView(option,lp);
        }
        choices.setBackgroundColor(0xff101011);choices.check(101);
        page.addView(choices);
        label(page,"读取角色、成员、物品、徽章、刻印、编队、事迹与主线。核对进度后另存为新档。",14,TEXT)
                .setPadding(0,dp(13),0,dp(4));
        label(page,"登录凭据、付费订单和聊天记录不会写入存档。",13,SOFT);
        label(page,"将连接游戏服务，可能使正在游玩的账号下线。请使用可信网络，避免在其他设备同时登录。",13,SOFT);
        consent=new CheckBox(this);consent.setText("这是我的账号，我授权本次读取并在本机新建存档");
        consent.setTextColor(TEXT);consent.setButtonTintList(android.content.res.ColorStateList.valueOf(ACCENT));
        consent.setTextSize(14);consent.setMinHeight(dp(52));page.addView(consent);
        LinearLayout foot=panel();foot.setGravity(Gravity.CENTER_VERTICAL);
        foot.setOrientation(wide ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL);
        status=label(foot,"",13,SOFT);
        if(wide)status.setLayoutParams(equal());
        start=new Button(this);start.setText("授权并读取");start.setTextColor(INK);
        start.setBackground(box(ACCENT,ACCENT)); start.setOnClickListener(v->begin());
        foot.addView(start,wide?dp(164):-1,dp(46));page.addView(foot);
        consent.setOnCheckedChangeListener((v,ok)->controls(!querying));
        scroll.addView(holder);setContentView(scroll);
    }
    private void controls(boolean enabled) {
        for (int i=0;i<3;i++) choices.getChildAt(i).setEnabled(enabled && (i<2||hasBili));
        consent.setEnabled(enabled);
        start.setEnabled(enabled && consent.isChecked());
        start.setAlpha(start.isEnabled()?1f:.45f);
    }
    private void begin() {
        if (closed || querying || !consent.isChecked() || !start.isEnabled()) return;
        int which=choices.getCheckedRadioButtonId();
        if(which==103 && !hasBili) return;
        try {
            if(!request.equals(readRequest())) {cancel();return;}
            // WebView reports a storage error if its first navigation is an offline error page.
            // The B client handles app availability before making its own network request.
            if (which!=103) {
                ConnectivityManager network=getSystemService(ConnectivityManager.class);
                if (network!=null && network.getActiveNetwork()==null) {
                    phase("error","当前设备未联网，请连接网络后重试。");
                    return;
                }
            }
            session=UUID.randomUUID().toString();
            phase("opening","正在打开官方授权页…");
            Intent intent=new Intent(this,which==103 ? BiliAuthActivity.class : LoginActivity.class);
            if (which==102) intent.putExtra("tap_app",true);
            startActivity(intent);
        } catch (Exception e) { failLogin("OPEN_FAILED"); }
    }
    static void acceptCredential(String value) {
        MainActivity a=current;
        if (a!=null && a.choices.getCheckedRadioButtonId()!=103) a.query(value,false);
    }
    static void acceptBiliGrant(Context ignored,String value) {
        MainActivity a=current;
        if (a!=null && a.choices.getCheckedRadioButtonId()==103) a.query(value,true);
    }
    private void query(String value, boolean bili) {
        if (closed || querying || session.isEmpty() || !consent.isChecked() ||
                !"waiting".equals(login.optString("phase"))) return;
        querying=true;
        phase("querying",bili ? "已收到 B 服授权，正在读取角色进度…" : "已取得登录凭据，正在读取角色进度…");
        worker=new Thread(() -> {
            owner.set(this);
            try {
                if (closed) return;
                if (!request.equals(readRequest())) throw new IOException("CANCELLED");
                JSONObject snapshot = bili ? GachaClient.query(this,BiliAuthClient.exchange(this,value))
                        : GachaClient.query(this,value);
                runOnUiThread(()->complete(snapshot));
            } catch (Exception e) {
                String code=e.getMessage();
                runOnUiThread(()->{if(!closed && current==this){querying=false;failLogin(code);}});
            } finally { connection=null;owner.remove(); }
        },"starfall-import");
        worker.start();
    }
    static JSONObject readSnapshot(Socket socket,byte[] enter) throws IOException {
        MainActivity a=owner.get();
        if(a==null || a.closed || a!=current) throw new IOException("CANCELLED");
        a.connection=socket;
        int[] seq={2};
        return new JSONObject(AccountSnapshot.collect(enter,(id,body)->{
            if(a.closed || a!=current || Thread.currentThread().isInterrupted() ||
                    !a.request.equals(a.readRequest())) throw new IOException("CANCELLED");
            socket.getOutputStream().write(Wire.frame(id,body,seq[0]++));
            Wire.Reply reply=Wire.response(socket,id+100000);
            if(reply.code!=0) throw new IOException("READ_FAILED");
            return reply.body;
        }));
    }
    private void complete(JSONObject result) {
        if (closed || current!=this) return;
        File part = new File(dir,"import.result.part");
        try {
            if (!request.equals(readRequest())) { finish();return; }
            result.put("request",request);
            byte[] encoded=result.toString().getBytes(StandardCharsets.UTF_8);
            if(encoded.length>3145728)throw new IOException();
            try(FileOutputStream output=new FileOutputStream(part)) {
                output.write(encoded);
                output.getFD().sync();
            }
            if (!request.equals(readRequest()) || !part.renameTo(new File(dir,"import.result"))) throw new IOException();
            phase("done","正在返回存档…");
            closed=true;
            finish();
        } catch(Exception e) {
            part.delete();
            querying=false;
            if("cancelled".equals(result.optString("status")))finish();
            else failLogin("STORAGE_ERROR");
        }
    }
    private void cancel() {
        if (closed) return;
        if(worker!=null)worker.interrupt();
        Socket s=connection;
        if(s!=null)try{s.close();}catch(IOException ignored){}
        complete(object("status","cancelled"));
    }
    @Override public void onBackPressed() { cancel(); }
    @Override protected void onDestroy() {
        closed=true;
        if(current==this) {current=null;session="";login=new JSONObject();}
        if(worker!=null)worker.interrupt();
        super.onDestroy();
    }
}
