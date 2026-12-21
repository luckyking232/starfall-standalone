package cn.starfall.gacha.local;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.*;
import static cn.starfall.gacha.local.Wire.*;

/** Project one already authenticated XL session onto the offline save vocabulary.
 * No auth payload, account identifiers or serialized server messages leave this class. */
final class AccountSnapshot {
    interface Reader {
        byte[] get(int request, byte[] args) throws IOException;
    }
    private static final byte[] EMPTY = new byte[0];

    private static void check(boolean ok) throws IOException {
        if (!ok) throw new IOException("INVALID_SNAPSHOT");
    }
    private static Map<String,Object> row() { return new LinkedHashMap<>(); }

    private static void numeric(Map<String,Object> out, List<Field> fields, int start, String... names) {
        for (String name : names) {
            if (!name.isEmpty()) out.put(name, number(fields, start));
            start++;
        }
    }
    private static String text(List<Field> r, int id) {
        return new String(bytes(r,id), StandardCharsets.UTF_8);
    }
    private static List<List<Field>> rows(List<Field> r, int id) throws IOException {
        List<List<Field>> out = new ArrayList<>();
        for (Field f : r) if (f.n == id) {
            check(f.w == 2);
            out.add(fields(f.bytes));
        }
        return out;
    }
    private static Map<String,Long> levels(List<Field> r, int id) throws IOException {
        Map<String,Long> out = new LinkedHashMap<>();
        for (List<Field> entry : rows(r,id)) {
            long k = number(entry,1);
            check(k > 0 && out.put(Long.toString(k),number(entry,2)) == null);
        }
        return out;
    }
    private static List<Long> ids(List<Field> r, int id) throws IOException {
        List<Long> out = new ArrayList<>();
        for (Field f : r) if (f.n == id) {
            if (f.w == 0) out.add(f.value);
            else {
                check(f.w == 2);
                int[] offset = {0};
                while (offset[0] < f.bytes.length) out.add(readVar(f.bytes,offset));
            }
        }
        return out;
    }

    private interface Projector {
        void accept(Map<String,Object> out, List<Field> in) throws IOException;
    }
    private static List<Map<String,Object>> table(Reader q, int request, long owner, int ownerField,
                                                  Projector projector) throws IOException {
        List<Map<String,Object>> result = new ArrayList<>();
        for (List<Field> raw : rows(fields(q.get(request,EMPTY)),1)) {
            long uid = number(raw,ownerField);
            check(uid == 0 || uid == owner);
            Map<String,Object> data = row();
            projector.accept(data,raw);
            result.add(data);
        }
        return result;
    }

    static Map<String,Object> collect(byte[] enter, Reader q) throws IOException {
        List<Field> hello = fields(enter);
        List<Field> actor = fields(bytes(hello,2));
        long uid = number(actor,2);
        check(number(hello,1)==1 && uid > 0 && number(actor,4)>0);
        Map<String,Object> account = row(), out = row();
        numeric(account,actor,3,"exp","level","power");
        numeric(account,actor,8,"faceId","createStamp","loginDays");
        account.put("name",text(actor,6));
        account.put("showFashionIds",ids(actor,19));
        numeric(account,actor,20,"showFashionIndex","birthday");
        account.put("portrait",number(fields(bytes(actor,18)),1));
        out.put("schema",1);
        out.put("actor",account);
        List<Map<String,Object>> cards = table(q,1401,uid,2,(c,r) -> {
            numeric(c,r,3,"cardId","level","quality","grade","","exp");
            c.put("skill2Level",levels(r,9));
            c.put("fashionId",number(r,12));
            c.put("ownFashionIds",levels(r,13));
            c.put("focus",number(r,18)!=0);
            c.put("handBookReward",number(r,19)!=0);
        });
        check(!cards.isEmpty());
        out.put("cards",cards);
        out.put("items",table(q,1301,uid,2,(m,r) -> numeric(m,r,3,"count","itemId","expireStamp")));
        out.put("fashions",levels(fields(q.get(1411,EMPTY)),1));
        out.put("badges",table(q,1701,uid,1,(m,r) -> {
            numeric(m,r,3,"badgeId","level","exp","mainAttribute");
            m.put("viceAttributes",ids(r,7));
            m.put("attributeLevels",levels(r,8));
            m.put("wearCardId",number(r,9));
            m.put("locked",number(r,10)!=0);
            m.put("isNew",number(r,11)!=0);
            m.put("costGold",number(r,12));
            m.put("resetViceAttributeLevels",levels(r,13));
        }));
        out.put("teams",table(q,1406,uid,1,(m,r) -> {
            m.put("teamId",number(r,2));
            m.put("name",text(r,3));
            m.put("cardIds",ids(r,4));
        }));
        out.put("sealWear",table(q,2401,uid,1,(m,r) -> {
            m.put("job",number(r,2));
            m.put("sealIds",ids(r,3));
            numeric(m,r,4,"bigSealLevel","bigSealQuality","bigSealAddUpLevel");
        }));
        List<Map<String,Object>> scenes = new ArrayList<>();
        for (List<Field> r : rows(fields(q.get(1501,blob(1,varint(1)))),1)) {
            if (number(r,1)!=1) continue;
            Map<String,Object> m=row();
            numeric(m,r,1,"sceneType","currentChapter","","","totalPassed","currentStage","rewardedChapter");
            scenes.add(m);
        }
        check(scenes.size()==1);
        out.put("scenes",scenes);
        out.put("storyList",ids(fields(q.get(1114,EMPTY)),1));
        out.put("plotIdLst",ids(fields(q.get(1123,EMPTY)),1));
        List<Field> monsters = fields(q.get(1310,EMPTY));
        out.put("storyMonsterIds",ids(monsters,1));
        out.put("clickedStoryEventId",ids(monsters,2));
        out.put("cardEvents",table(q,1413,uid,1,(m,r) -> {
            m.put("cardId",number(r,2));
            m.put("eventIds",ids(r,3));
        }));
        return out;
    }
}
