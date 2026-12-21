package cn.starfall.gacha.local;

import android.app.Activity;
import android.app.Dialog;
import android.app.Fragment;
import android.content.Intent;
import android.os.Bundle;
import android.view.ContextThemeWrapper;
import android.view.KeyEvent;
import android.view.View;
import android.view.WindowManager;
import java.util.ArrayDeque;

/** Login views are hosted by the current Unity activity, including the SSO result callback. */
public abstract class ImportPanel extends ContextThemeWrapper {
    static final int RESULT_OK = Activity.RESULT_OK;
    private static Host host;
    private final Host owner;
    private Intent intent;
    private View content;
    private boolean finishing;

    public static void open(Activity activity) {
        activity.runOnUiThread(() -> {
            if (host!=null || activity.isFinishing() || activity.isDestroyed()) return;
            Host fresh=new Host();
            try {
                activity.getFragmentManager().beginTransaction().add(fresh,"standalone-import").commit();
                host=fresh;
            } catch (IllegalStateException e) {
                android.widget.Toast.makeText(activity,"请返回存档页后重试",android.widget.Toast.LENGTH_SHORT).show();
            }
        });
    }

    public static final class Host extends Fragment {
        final ArrayDeque<ImportPanel> stack=new ArrayDeque<>();
        Dialog dialog;
        @Override public void onActivityCreated(Bundle state) {
            super.onActivityCreated(state);
            Activity a=getActivity();
            dialog=new Dialog(a,android.R.style.Theme_Material_NoActionBar_Fullscreen);
            dialog.setCanceledOnTouchOutside(false);
            dialog.setCancelable(false);
            dialog.setOnKeyListener((d,key,event)->{
                if (key!=KeyEvent.KEYCODE_BACK) return false;
                ImportPanel top=stack.peek();
                if (event.getAction()==KeyEvent.ACTION_UP && top!=null) top.onBackPressed();
                return true;
            });
            open(new MainActivity(),new Intent());
        }
        void open(ImportPanel panel, Intent target) {
            stack.push(panel);
            panel.intent=target;
            panel.onCreate(null);
        }
        void display(View content) {
            // Show Unity's archive backdrop through the channel chooser only.
            boolean chooser=stack.peek() instanceof MainActivity;
            dialog.getWindow().setBackgroundDrawable(new android.graphics.drawable.ColorDrawable(
                    chooser ? android.graphics.Color.TRANSPARENT : android.graphics.Color.BLACK));
            if (chooser) dialog.getWindow().clearFlags(WindowManager.LayoutParams.FLAG_SECURE);
            else dialog.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
            dialog.setContentView(content);
            if (!dialog.isShowing())dialog.show();
            dialog.getWindow().setLayout(-1,-1);
        }
        @Override public void onResume() {
            super.onResume();
            if (!stack.isEmpty())stack.peek().onResume();
        }
        @Override public void onActivityResult(int code,int result,Intent data) {
            if (!stack.isEmpty())stack.peek().onActivityResult(code,result,data);
        }
        @Override public void onDestroy() {
            while(!stack.isEmpty()) {
                ImportPanel panel=stack.pop();
                panel.finishing=true;
                panel.onDestroy();
            }
            if (dialog!=null)dialog.dismiss();
            if (host==this)host=null;
            super.onDestroy();
        }
    }

    ImportPanel() {
        super(host.getActivity(),android.R.style.Theme_Material_NoActionBar);
        owner=host;
    }
    protected void onCreate(Bundle state) {}
    protected void onDestroy() {}
    protected void onResume() {}
    protected void onActivityResult(int code,int result,Intent data) {}
    public void onBackPressed() { finish(); }
    public Intent getIntent() {return intent;}
    public boolean isFinishing() {return finishing || owner!=host || owner.getActivity()==null || owner.getActivity().isFinishing();}
    public void setContentView(View view) {content=view;owner.display(view);}
    public void runOnUiThread(Runnable run) {
        Activity a=owner.getActivity();
        if(a!=null && !isFinishing())a.runOnUiThread(run);
    }
    public void startActivityForResult(Intent target,int code) {owner.startActivityForResult(target,code);}
    @Override public void startActivity(Intent target) {
        String cls=target.getComponent()==null ? "" : target.getComponent().getClassName();
        if(cls.equals(MainActivity.class.getName()))return; // Bilibili closes its view next.
        if(cls.equals(LoginActivity.class.getName()))owner.open(new LoginActivity(),target);
        else if(cls.equals(BiliAuthActivity.class.getName()))owner.open(new BiliAuthActivity(),target);
        else owner.startActivity(target);
    }
    public void finish() {
        if (finishing || owner.stack.peek()!=this)return;
        finishing=true;
        owner.stack.pop();
        onDestroy();
        ImportPanel parent=owner.stack.peek();
        if(parent==null) {
            owner.dialog.dismiss();
            owner.getFragmentManager().beginTransaction().remove(owner).commitAllowingStateLoss();
        } else {
            owner.display(parent.content);
            parent.onResume();
        }
    }
}
