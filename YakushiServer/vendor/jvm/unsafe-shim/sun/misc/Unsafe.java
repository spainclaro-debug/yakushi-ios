// Minimal sun.misc.Unsafe for the iOS Java 27 image (which ships java.base
// only). Delegates to jdk.internal.misc.Unsafe; the app passes
// --add-exports java.base/jdk.internal.misc=ALL-UNNAMED.
package sun.misc;

import java.lang.reflect.Field;
import java.nio.ByteOrder;

public final class Unsafe {
    private static final sun.misc.Unsafe theUnsafe = new Unsafe();
    private static final jdk.internal.misc.Unsafe IMPL = jdk.internal.misc.Unsafe.getUnsafe();

    public static final int ARRAY_BOOLEAN_BASE_OFFSET = (int) IMPL.arrayBaseOffset(boolean[].class);
    public static final int ARRAY_BYTE_BASE_OFFSET = (int) IMPL.arrayBaseOffset(byte[].class);
    public static final int ARRAY_CHAR_BASE_OFFSET = (int) IMPL.arrayBaseOffset(char[].class);
    public static final int ARRAY_SHORT_BASE_OFFSET = (int) IMPL.arrayBaseOffset(short[].class);
    public static final int ARRAY_INT_BASE_OFFSET = (int) IMPL.arrayBaseOffset(int[].class);
    public static final int ARRAY_LONG_BASE_OFFSET = (int) IMPL.arrayBaseOffset(long[].class);
    public static final int ARRAY_FLOAT_BASE_OFFSET = (int) IMPL.arrayBaseOffset(float[].class);
    public static final int ARRAY_DOUBLE_BASE_OFFSET = (int) IMPL.arrayBaseOffset(double[].class);
    public static final int ARRAY_OBJECT_BASE_OFFSET = (int) IMPL.arrayBaseOffset(Object[].class);
    public static final int ARRAY_BOOLEAN_INDEX_SCALE = (int) IMPL.arrayIndexScale(boolean[].class);
    public static final int ARRAY_BYTE_INDEX_SCALE = (int) IMPL.arrayIndexScale(byte[].class);
    public static final int ARRAY_CHAR_INDEX_SCALE = (int) IMPL.arrayIndexScale(char[].class);
    public static final int ARRAY_SHORT_INDEX_SCALE = (int) IMPL.arrayIndexScale(short[].class);
    public static final int ARRAY_INT_INDEX_SCALE = (int) IMPL.arrayIndexScale(int[].class);
    public static final int ARRAY_LONG_INDEX_SCALE = (int) IMPL.arrayIndexScale(long[].class);
    public static final int ARRAY_FLOAT_INDEX_SCALE = (int) IMPL.arrayIndexScale(float[].class);
    public static final int ARRAY_DOUBLE_INDEX_SCALE = (int) IMPL.arrayIndexScale(double[].class);
    public static final int ARRAY_OBJECT_INDEX_SCALE = (int) IMPL.arrayIndexScale(Object[].class);
    public static final int ADDRESS_SIZE = IMPL.addressSize();
    public static final int PAGE_SIZE = IMPL.pageSize();

    private Unsafe() {}

    public static Unsafe getUnsafe() { return theUnsafe; }

    public int addressSize() { return IMPL.addressSize(); }
    public int pageSize() { return IMPL.pageSize(); }
    public int arrayBaseOffset(Class<?> type) { return (int) IMPL.arrayBaseOffset(type); }
    public int arrayIndexScale(Class<?> type) { return (int) IMPL.arrayIndexScale(type); }
    public long objectFieldOffset(Field field) { return IMPL.objectFieldOffset(field); }
    public long staticFieldOffset(Field field) { return IMPL.staticFieldOffset(field); }
    public Object staticFieldBase(Field field) { return IMPL.staticFieldBase(field); }
    public boolean shouldBeInitialized(Class<?> type) { return IMPL.shouldBeInitialized(type); }
    public void ensureClassInitialized(Class<?> type) { IMPL.ensureClassInitialized(type); }
    public Object allocateInstance(Class<?> type) throws InstantiationException { return IMPL.allocateInstance(type); }
    public long allocateMemory(long bytes) { return IMPL.allocateMemory(bytes); }
    public long reallocateMemory(long address, long bytes) { return IMPL.reallocateMemory(address, bytes); }
    public void freeMemory(long address) { IMPL.freeMemory(address); }
    public void setMemory(long address, long bytes, byte value) { IMPL.setMemory(address, bytes, value); }
    public void setMemory(Object base, long offset, long bytes, byte value) { IMPL.setMemory(base, offset, bytes, value); }
    public void copyMemory(long source, long destination, long bytes) { IMPL.copyMemory(source, destination, bytes); }
    public void copyMemory(Object srcBase, long srcOffset, Object dstBase, long dstOffset, long bytes) {
        IMPL.copyMemory(srcBase, srcOffset, dstBase, dstOffset, bytes);
    }
    public byte getByte(long address) { return IMPL.getByte(address); }
    public void putByte(long address, byte value) { IMPL.putByte(address, value); }
    public short getShort(long address) { return IMPL.getShort(address); }
    public void putShort(long address, short value) { IMPL.putShort(address, value); }
    public char getChar(long address) { return IMPL.getChar(address); }
    public void putChar(long address, char value) { IMPL.putChar(address, value); }
    public int getInt(long address) { return IMPL.getInt(address); }
    public void putInt(long address, int value) { IMPL.putInt(address, value); }
    public long getLong(long address) { return IMPL.getLong(address); }
    public void putLong(long address, long value) { IMPL.putLong(address, value); }
    public float getFloat(long address) { return IMPL.getFloat(address); }
    public void putFloat(long address, float value) { IMPL.putFloat(address, value); }
    public double getDouble(long address) { return IMPL.getDouble(address); }
    public void putDouble(long address, double value) { IMPL.putDouble(address, value); }
    public byte getByte(Object base, long offset) { return IMPL.getByte(base, offset); }
    public void putByte(Object base, long offset, byte value) { IMPL.putByte(base, offset, value); }
    public short getShort(Object base, long offset) { return IMPL.getShort(base, offset); }
    public void putShort(Object base, long offset, short value) { IMPL.putShort(base, offset, value); }
    public char getChar(Object base, long offset) { return IMPL.getChar(base, offset); }
    public void putChar(Object base, long offset, char value) { IMPL.putChar(base, offset, value); }
    public int getInt(Object base, long offset) { return IMPL.getInt(base, offset); }
    public void putInt(Object base, long offset, int value) { IMPL.putInt(base, offset, value); }
    public long getLong(Object base, long offset) { return IMPL.getLong(base, offset); }
    public void putLong(Object base, long offset, long value) { IMPL.putLong(base, offset, value); }
    public float getFloat(Object base, long offset) { return IMPL.getFloat(base, offset); }
    public void putFloat(Object base, long offset, float value) { IMPL.putFloat(base, offset, value); }
    public double getDouble(Object base, long offset) { return IMPL.getDouble(base, offset); }
    public void putDouble(Object base, long offset, double value) { IMPL.putDouble(base, offset, value); }
    public Object getObject(Object base, long offset) { return IMPL.getReference(base, offset); }
    public void putObject(Object base, long offset, Object value) { IMPL.putReference(base, offset, value); }
    public boolean getBoolean(Object base, long offset) { return IMPL.getBoolean(base, offset); }
    public void putBoolean(Object base, long offset, boolean value) { IMPL.putBoolean(base, offset, value); }
    public boolean getBoolean(Object base, long offset, boolean x) { return getBoolean(base, offset); }
    public byte getByte(long address, byte x) { return getByte(address); }
    public byte getByte(Object base, long offset, byte x) { return getByte(base, offset); }
    public Object getObjectVolatile(Object base, long offset) { return IMPL.getReferenceVolatile(base, offset); }
    public void putObjectVolatile(Object base, long offset, Object value) { IMPL.putReferenceVolatile(base, offset, value); }
    public int getIntVolatile(Object base, long offset) { return IMPL.getIntVolatile(base, offset); }
    public void putIntVolatile(Object base, long offset, int value) { IMPL.putIntVolatile(base, offset, value); }
    public long getLongVolatile(Object base, long offset) { return IMPL.getLongVolatile(base, offset); }
    public void putLongVolatile(Object base, long offset, long value) { IMPL.putLongVolatile(base, offset, value); }
    public long getAndAddLong(Object base, long offset, long delta) { return IMPL.getAndAddLong(base, offset, delta); }
    public int getAndAddInt(Object base, long offset, int delta) { return IMPL.getAndAddInt(base, offset, delta); }
    public long getAndSetLong(Object base, long offset, long value) { return IMPL.getAndSetLong(base, offset, value); }
    public Object getAndSetObject(Object base, long offset, Object value) { return IMPL.getAndSetReference(base, offset, value); }
    public boolean compareAndSwapLong(Object base, long offset, long expected, long value) { return IMPL.compareAndSetLong(base, offset, expected, value); }
    public boolean compareAndSwapInt(Object base, long offset, int expected, int value) { return IMPL.compareAndSetInt(base, offset, expected, value); }
    public boolean compareAndSwapObject(Object base, long offset, Object expected, Object value) {
        return IMPL.compareAndSetReference(base, offset, expected, value);
    }
    public void loadFence() { IMPL.loadFence(); }
    public void storeFence() { IMPL.storeFence(); }
    public void fullFence() { IMPL.fullFence(); }
}
