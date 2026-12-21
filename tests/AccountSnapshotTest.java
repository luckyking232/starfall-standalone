package cn.starfall.gacha.local;

import static cn.starfall.gacha.local.Wire.*;
import java.io.IOException;
import java.io.ByteArrayInputStream;
import java.net.Socket;
import java.nio.ByteBuffer;
import java.util.*;
import java.nio.charset.StandardCharsets;

public final class AccountSnapshotTest {
    static final byte[] EMPTY = new byte[0];
    static Socket replyStream(byte[] frame) {
        return new Socket() {
            final ByteArrayInputStream input=new ByteArrayInputStream(frame);
            @Override public void setSoTimeout(int timeout) {}
            @Override public ByteArrayInputStream getInputStream() { return input; }
        };
    }
    static void checkLargeReply() throws Exception {
        int expected=101701;
        for(int size:new int[]{32,65522,65523,130621}) {
            byte[] body=new byte[size];
            body[size-1]=77;
            byte[] packet=join(blob(1,join(integer(1,expected),integer(3,5))),blob(2,body));
            byte[] frame=join(ByteBuffer.allocate(8).putInt(packet.length).putInt(expected & 65535).array(),packet);
            assert Arrays.equals(Wire.response(replyStream(frame),expected).body,body);
        }
        for(int length:new int[]{-1,0,3145729}) {
            try {
                Wire.response(replyStream(ByteBuffer.allocate(8).putInt(length).putInt(0).array()),expected);
                throw new AssertionError("invalid length accepted");
            } catch(IOException ex) { assert "INVALID_FRAME".equals(ex.getMessage()); }
        }
    }
    static byte[] msg(long uid) {
        return join(integer(1, 1), blob(2, join(blob(1, "never-store".getBytes(StandardCharsets.UTF_8)),
                integer(2, uid), integer(4, 32), blob(6, "Alice".getBytes(StandardCharsets.UTF_8)),
                blob(13, "secret-device".getBytes(StandardCharsets.UTF_8)))));
    }
    static byte[] response(int id, long uid) {
        switch (id) {
            case 1401: return blob(1, join(integer(1, 943210299L), integer(2, uid), integer(3, 10000101),
                    integer(4, 1), blob(9, join(integer(1, 10), integer(2, 1)))));
            case 1301: return blob(1, join(integer(1, 943210300L), integer(2, uid), integer(3, 125), integer(4, 21000001)));
            case 1501: return blob(1, join(integer(1, 1), integer(2, 50000101), integer(6, 50110101)));
            case 1406: return blob(1, join(integer(1, uid), integer(2, 1), blob(4, varint(10000101))));
            case 1411: return blob(1, join(integer(1,12001011), integer(2,1700000000)));
            case 1701: return blob(1, join(integer(1,uid),integer(2,943211111),integer(3,12345),
                    integer(6,17),blob(7,join(varint(12),varint(15))),integer(9,10000101),integer(10,1)));
            case 2401: return blob(1, join(integer(1,uid),integer(2,1),integer(3,21012345),integer(4,7)));
            case 1413: return blob(1, join(integer(1,uid),integer(2,10000101),integer(3,65)));
            case 1114: return join(integer(1, 42), blob(1, join(varint(43), varint(88))));
            default: return EMPTY;
        }
    }
    static void rejects(AccountSnapshot.Reader query) throws Exception {
        try {
            AccountSnapshot.collect(msg(8900102), query);
            throw new AssertionError("invalid snapshot accepted");
        } catch (IOException expected) {}
    }
    public static void main(String[] args) throws Exception {
        checkLargeReply();
        Set<Integer> calls = new HashSet<>();
        Map<String,Object> out = AccountSnapshot.collect(msg(8900102), (id, body) -> {
            assert calls.add(id);
            return response(id, 8900102);
        });
        assert calls.equals(new HashSet<>(Arrays.asList(1301,1401,1411,1701,1406,1114,1501,2401,1123,1310,1413)));
        String text = out.toString();
        assert text.contains("Alice") && text.contains("count=125") && text.contains("storyList=[42, 43, 88]");
        assert text.contains("cardIds=[10000101]") && text.contains("skill2Level={10=1}");
        assert text.contains("locked=true") && text.contains("viceAttributes=[12, 15]");
        assert text.contains("bigSealLevel=7") && text.contains("eventIds=[65]") && text.contains("12001011=1700000000");
        for (String bad : Arrays.asList("8900102", "943210299", "943210300", "943211111",
                "never-store", "secret-device", "openId", "token"))
            assert !text.contains(bad) : bad;
        rejects((id,body) -> response(id, 8900103));
        rejects((id,body) -> EMPTY);
        rejects((id,body) -> { if (id == 1701) throw new IOException("cancel"); return response(id,8900102); });
        rejects((id,body) -> id==1114 ? blob(1,new byte[]{(byte)128}) : response(id,8900102));
    }
}
