package dev.perry.app;

import android.Manifest;
import android.app.Activity;
import android.bluetooth.BluetoothAdapter;
import android.bluetooth.BluetoothDevice;
import android.bluetooth.BluetoothGatt;
import android.bluetooth.BluetoothGattCallback;
import android.bluetooth.BluetoothGattCharacteristic;
import android.bluetooth.BluetoothGattDescriptor;
import android.bluetooth.BluetoothGattService;
import android.bluetooth.BluetoothManager;
import android.bluetooth.le.BluetoothLeScanner;
import android.bluetooth.le.ScanCallback;
import android.bluetooth.le.ScanFilter;
import android.bluetooth.le.ScanRecord;
import android.bluetooth.le.ScanResult;
import android.bluetooth.le.ScanSettings;
import android.content.Context;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.os.ParcelUuid;
import android.util.SparseArray;

import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ConcurrentLinkedQueue;

import org.libsdl.app.SDLActivity;

/**
 * Bluetooth Low Energy for Perry's CoreBluetooth: the scanner and GATT of android.bluetooth, driven
 * from native code through {@link #command}. Requests are tab separated lines; what happens
 * afterwards (scan results, connections, the services of a device, the answers to reads and writes)
 * is queued as events, which the native side takes with the "events" command.
 */
public final class PerryBluetooth {
    private static final int REQUEST_CODE = 0x7B1E;
    private static final UUID CCCD = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb");

    private static final ConcurrentLinkedQueue<String> events = new ConcurrentLinkedQueue<String>();
    private static final Handler main = new Handler(Looper.getMainLooper());
    private static final Map<String, Link> links = new HashMap<String, Link>();
    private static BluetoothAdapter adapter;
    private static ScanCallback scanCallback;
    private static boolean asked;

    private PerryBluetooth() {}

    // MARK: Native entry

    /** Runs a request, giving its reply: the events for "events", else "ok" or "error\t..." . */
    public static synchronized String command(String request) {
        String[] f = request.split("\t", -1);
        try {
            switch (f[0]) {
                case "events": return drain();
                case "state": return state();
                case "authorize": authorize(); return "ok";
                case "scan": if (f[1].equals("start")) scan(f[2], f[3].equals("1")); else stopScan(); return "ok";
                case "connect": connect(f[1]); return "ok";
                case "disconnect": disconnect(f[1]); return "ok";
                case "read": read(f[1], i(f[2]), i(f[3]), -1, f[4]); return "ok";
                case "dread": read(f[1], i(f[2]), i(f[3]), i(f[4]), f[5]); return "ok";
                case "write": write(f[1], i(f[2]), i(f[3]), -1, i(f[4]), unhex(f[5]), f[6]); return "ok";
                case "dwrite": write(f[1], i(f[2]), i(f[3]), i(f[4]), 2, unhex(f[5]), f[6]); return "ok";
                case "notify": notify(f[1], i(f[2]), i(f[3]), f[4].equals("1"), f[5]); return "ok";
                case "rssi": rssi(f[1], f[2]); return "ok";
                default: return "error\tunknown request " + f[0];
            }
        } catch (Throwable t) {
            return "error\t" + t;
        }
    }

    private static String drain() {
        StringBuilder out = new StringBuilder();
        String line;
        while ((line = events.poll()) != null) {
            if (out.length() > 0) out.append('\n');
            out.append(line);
        }
        return out.toString();
    }

    private static void emit(String... fields) {
        StringBuilder line = new StringBuilder();
        for (int n = 0; n < fields.length; n++) {
            if (n > 0) line.append('\t');
            line.append(fields[n] == null ? "" : fields[n].replace('\t', ' ').replace('\n', ' '));
        }
        events.add(line.toString());
    }

    private static int i(String s) { return Integer.parseInt(s); }

    // MARK: State and permissions

    private static Context context() { return SDLActivity.getContext(); }

    private static BluetoothAdapter adapter() {
        if (adapter == null) {
            Context context = context();
            if (context != null) {
                BluetoothManager manager = (BluetoothManager) context.getSystemService(Context.BLUETOOTH_SERVICE);
                if (manager != null) adapter = manager.getAdapter();
            }
        }
        return adapter;
    }

    private static String[] permissions() {
        if (Build.VERSION.SDK_INT >= 31) {
            return new String[] { Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT };
        }
        return new String[] { Manifest.permission.ACCESS_FINE_LOCATION };
    }

    private static boolean authorized() {
        Context context = context();
        if (context == null) return false;
        for (String permission : permissions()) {
            if (context.checkSelfPermission(permission) != PackageManager.PERMISSION_GRANTED) return false;
        }
        return true;
    }

    /** "supported", "enabled" and "authorized" as 0 or 1, and whether the user was asked. */
    private static String state() {
        BluetoothAdapter adapter = adapter();
        boolean supported = adapter != null && context().getPackageManager().hasSystemFeature(PackageManager.FEATURE_BLUETOOTH_LE);
        boolean enabled = false;
        if (supported) {
            try { enabled = adapter.isEnabled(); } catch (SecurityException e) { enabled = false; }
        }
        return (supported ? "1" : "0") + "\t" + (enabled ? "1" : "0") + "\t" + (authorized() ? "1" : "0") + "\t" + (asked ? "1" : "0");
    }

    /** Asks for the permissions scanning and connecting need, once. */
    private static void authorize() {
        if (authorized() || asked) return;
        final Context context = context();
        if (!(context instanceof Activity)) return;
        asked = true;
        final Activity activity = (Activity) context;
        activity.runOnUiThread(new Runnable() {
            public void run() { activity.requestPermissions(permissions(), REQUEST_CODE); }
        });
    }

    /** The activity's answer to the permission request. */
    public static void onRequestPermissionsResult(int requestCode, String[] permissions, int[] results) {
        if (requestCode == REQUEST_CODE) emit("permission", authorized() ? "1" : "0");
    }

    // MARK: Scanning

    private static void scan(String uuids, boolean duplicates) {
        BluetoothAdapter adapter = adapter();
        if (adapter == null || !authorized()) return;
        BluetoothLeScanner scanner = adapter.getBluetoothLeScanner();
        if (scanner == null) return;
        stopScan();
        List<ScanFilter> filters = new ArrayList<ScanFilter>();
        if (!uuids.isEmpty()) {
            for (String uuid : uuids.split(",")) {
                filters.add(new ScanFilter.Builder().setServiceUuid(new ParcelUuid(UUID.fromString(uuid))).build());
            }
        }
        ScanSettings settings = new ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build();
        scanCallback = new ScanCallback() {
            @Override public void onScanResult(int type, ScanResult result) { report(result); }
            @Override public void onBatchScanResults(List<ScanResult> results) { for (ScanResult r : results) report(r); }
            @Override public void onScanFailed(int error) { emit("scanfailed", String.valueOf(error)); }
        };
        scanner.startScan(filters.isEmpty() ? null : filters, settings, scanCallback);
    }

    private static void stopScan() {
        BluetoothAdapter adapter = adapter();
        if (scanCallback == null || adapter == null) return;
        BluetoothLeScanner scanner = adapter.getBluetoothLeScanner();
        try { if (scanner != null) scanner.stopScan(scanCallback); } catch (RuntimeException e) { }
        scanCallback = null;
    }

    private static void report(ScanResult result) {
        BluetoothDevice device = result.getDevice();
        ScanRecord record = result.getScanRecord();
        String name = record == null ? null : record.getDeviceName();
        if (name == null) {
            try { name = device.getName(); } catch (SecurityException e) { name = null; }
        }
        StringBuilder uuids = new StringBuilder(), service = new StringBuilder();
        String manufacturer = "";
        int power = Integer.MIN_VALUE;
        if (record != null) {
            List<ParcelUuid> advertised = record.getServiceUuids();
            if (advertised != null) {
                for (ParcelUuid uuid : advertised) {
                    if (uuids.length() > 0) uuids.append(',');
                    uuids.append(uuid.getUuid().toString());
                }
            }
            SparseArray<byte[]> data = record.getManufacturerSpecificData();
            if (data != null && data.size() > 0) manufacturer = data.keyAt(0) + ":" + hex(data.valueAt(0));
            Map<ParcelUuid, byte[]> serviceData = record.getServiceData();
            if (serviceData != null) {
                for (Map.Entry<ParcelUuid, byte[]> entry : serviceData.entrySet()) {
                    if (service.length() > 0) service.append(',');
                    service.append(entry.getKey().getUuid().toString()).append(':').append(hex(entry.getValue()));
                }
            }
            power = record.getTxPowerLevel();
        }
        boolean connectable = Build.VERSION.SDK_INT < 26 || result.isConnectable();
        emit("scan", device.getAddress(), name, String.valueOf(result.getRssi()), connectable ? "1" : "0",
             power == Integer.MIN_VALUE ? "" : String.valueOf(power), uuids.toString(), manufacturer, service.toString());
    }

    // MARK: Connections

    /** A connection: the operations on it run one at a time, as GATT allows. */
    private static final class Link {
        final String address;
        BluetoothGatt gatt;
        final ArrayDeque<Operation> queue = new ArrayDeque<Operation>();
        Operation current;
        List<BluetoothGattService> services = new ArrayList<BluetoothGattService>();
        boolean connected;

        Link(String address) { this.address = address; }

        void run(Operation operation) {
            queue.add(operation);
            next();
        }

        void next() {
            if (current != null) return;
            current = queue.poll();
            if (current == null) return;
            final Operation operation = current;
            boolean started;
            try { started = operation.start(this); } catch (RuntimeException e) { started = false; }
            if (!started) finish(operation, 133, null);
            else main.postDelayed(operation.timeout, 30000);
        }

        /** Ends the running operation, with GATT's status. */
        void finish(Operation operation, int status, byte[] value) {
            if (current != operation) return;
            main.removeCallbacks(operation.timeout);
            current = null;
            emit("done", operation.id, String.valueOf(status), value == null ? "" : hex(value));
            next();
        }

        void abort() {
            Operation operation = current;
            current = null;
            if (operation != null) {
                main.removeCallbacks(operation.timeout);
                emit("done", operation.id, "133", "");
            }
            Operation queued;
            while ((queued = queue.poll()) != null) emit("done", queued.id, "133", "");
        }
    }

    private abstract static class Operation {
        final String id;
        final Runnable timeout;
        Operation(final Link link, String id) {
            this.id = id;
            final Operation self = this;
            this.timeout = new Runnable() {
                public void run() { synchronized (PerryBluetooth.class) { link.finish(self, 133, null); } }
            };
        }
        abstract boolean start(Link link);
    }

    private static final BluetoothGattCallback callback = new BluetoothGattCallback() {
        private Link link(BluetoothGatt gatt) { return links.get(gatt.getDevice().getAddress()); }

        @Override public void onConnectionStateChange(BluetoothGatt gatt, int status, int newState) {
            synchronized (PerryBluetooth.class) {
                Link link = link(gatt);
                if (link == null) { gatt.close(); return; }
                if (newState == 2) {
                    link.connected = true;
                    emit("connected", link.address);
                    if (Build.VERSION.SDK_INT >= 21 && gatt.requestMtu(247)) return;
                    gatt.discoverServices();
                } else if (newState == 0) {
                    boolean was = link.connected;
                    link.connected = false;
                    link.abort();
                    links.remove(link.address);
                    gatt.close();
                    emit("disconnected", link.address, String.valueOf(status), was ? "1" : "0");
                }
            }
        }

        @Override public void onMtuChanged(BluetoothGatt gatt, int mtu, int status) {
            synchronized (PerryBluetooth.class) {
                Link link = link(gatt);
                if (link == null) return;
                if (status == 0) emit("mtu", link.address, String.valueOf(mtu));
                gatt.discoverServices();
            }
        }

        @Override public void onServicesDiscovered(BluetoothGatt gatt, int status) {
            synchronized (PerryBluetooth.class) {
                Link link = link(gatt);
                if (link == null) return;
                link.services = gatt.getServices();
                for (int s = 0; s < link.services.size(); s++) {
                    BluetoothGattService service = link.services.get(s);
                    emit("S", link.address, String.valueOf(s), service.getUuid().toString(),
                         service.getType() == BluetoothGattService.SERVICE_TYPE_PRIMARY ? "1" : "0");
                    List<BluetoothGattCharacteristic> characteristics = service.getCharacteristics();
                    for (int c = 0; c < characteristics.size(); c++) {
                        BluetoothGattCharacteristic characteristic = characteristics.get(c);
                        emit("C", link.address, String.valueOf(s), String.valueOf(c), characteristic.getUuid().toString(),
                             String.valueOf(characteristic.getProperties()));
                        List<BluetoothGattDescriptor> descriptors = characteristic.getDescriptors();
                        for (int d = 0; d < descriptors.size(); d++) {
                            emit("D", link.address, String.valueOf(s), String.valueOf(c), String.valueOf(d),
                                 descriptors.get(d).getUuid().toString());
                        }
                    }
                }
                emit("resolved", link.address, String.valueOf(status));
            }
        }

        @Override public void onCharacteristicRead(BluetoothGatt gatt, BluetoothGattCharacteristic characteristic, int status) {
            synchronized (PerryBluetooth.class) {
                Link link = link(gatt);
                if (link != null && link.current != null) link.finish(link.current, status, characteristic.getValue());
            }
        }

        @Override public void onCharacteristicWrite(BluetoothGatt gatt, BluetoothGattCharacteristic characteristic, int status) {
            synchronized (PerryBluetooth.class) {
                Link link = link(gatt);
                if (link != null && link.current != null) link.finish(link.current, status, null);
            }
        }

        @Override public void onCharacteristicChanged(BluetoothGatt gatt, BluetoothGattCharacteristic characteristic) {
            synchronized (PerryBluetooth.class) {
                Link link = link(gatt);
                if (link == null) return;
                int s = link.services.indexOf(characteristic.getService());
                if (s < 0) return;
                int c = characteristic.getService().getCharacteristics().indexOf(characteristic);
                byte[] value = characteristic.getValue();
                emit("changed", link.address, String.valueOf(s), String.valueOf(c), value == null ? "" : hex(value));
            }
        }

        @Override public void onDescriptorRead(BluetoothGatt gatt, BluetoothGattDescriptor descriptor, int status) {
            synchronized (PerryBluetooth.class) {
                Link link = link(gatt);
                if (link != null && link.current != null) link.finish(link.current, status, descriptor.getValue());
            }
        }

        @Override public void onDescriptorWrite(BluetoothGatt gatt, BluetoothGattDescriptor descriptor, int status) {
            synchronized (PerryBluetooth.class) {
                Link link = link(gatt);
                if (link != null && link.current != null) link.finish(link.current, status, null);
            }
        }

        @Override public void onReadRemoteRssi(BluetoothGatt gatt, int rssi, int status) {
            synchronized (PerryBluetooth.class) {
                Link link = link(gatt);
                if (link != null && link.current != null) link.finish(link.current, status, new byte[] { (byte) rssi });
            }
        }
    };

    private static void connect(String address) {
        BluetoothAdapter adapter = adapter();
        if (adapter == null || !authorized()) { emit("disconnected", address, "133", "0"); return; }
        if (links.containsKey(address)) return;
        BluetoothDevice device = adapter.getRemoteDevice(address);
        Link link = new Link(address);
        links.put(address, link);
        // Scanning and connecting at once makes some controllers fail the connection.
        link.gatt = Build.VERSION.SDK_INT >= 23
            ? device.connectGatt(context(), false, callback, BluetoothDevice.TRANSPORT_LE)
            : device.connectGatt(context(), false, callback);
        if (link.gatt == null) {
            links.remove(address);
            emit("disconnected", address, "133", "0");
        }
    }

    private static void disconnect(String address) {
        Link link = links.get(address);
        if (link == null) { emit("disconnected", address, "0", "0"); return; }
        if (!link.connected) {
            // A connection still being made is cancelled by closing it.
            link.gatt.disconnect();
            link.gatt.close();
            link.abort();
            links.remove(address);
            emit("disconnected", address, "0", "0");
            return;
        }
        link.gatt.disconnect();
    }

    private static BluetoothGattCharacteristic characteristic(Link link, int s, int c) {
        return link.services.get(s).getCharacteristics().get(c);
    }

    private static void read(String address, final int s, final int c, final int d, String id) {
        Link link = links.get(address);
        if (link == null) { emit("done", id, "133", ""); return; }
        link.run(new Operation(link, id) {
            boolean start(Link link) {
                BluetoothGattCharacteristic characteristic = characteristic(link, s, c);
                return d < 0 ? link.gatt.readCharacteristic(characteristic)
                             : link.gatt.readDescriptor(characteristic.getDescriptors().get(d));
            }
        });
    }

    /** type 1: without response, 2: a descriptor, else with response. */
    private static void write(String address, final int s, final int c, final int d, final int type, final byte[] value, String id) {
        Link link = links.get(address);
        if (link == null) { emit("done", id, "133", ""); return; }
        link.run(new Operation(link, id) {
            boolean start(Link link) {
                BluetoothGattCharacteristic characteristic = characteristic(link, s, c);
                if (d >= 0) {
                    BluetoothGattDescriptor descriptor = characteristic.getDescriptors().get(d);
                    descriptor.setValue(value);
                    return link.gatt.writeDescriptor(descriptor);
                }
                characteristic.setWriteType(type == 1 ? BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE
                                                      : BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT);
                characteristic.setValue(value);
                boolean started = link.gatt.writeCharacteristic(characteristic);
                // Without a response there is no callback: done once it is queued.
                if (started && type == 1) {
                    final Operation self = this;
                    main.post(new Runnable() {
                        public void run() { synchronized (PerryBluetooth.class) { link.finish(self, 0, null); } }
                    });
                }
                return started;
            }
        });
    }

    private static void notify(String address, final int s, final int c, final boolean enabled, String id) {
        Link link = links.get(address);
        if (link == null) { emit("done", id, "133", ""); return; }
        link.run(new Operation(link, id) {
            boolean start(Link link) {
                BluetoothGattCharacteristic characteristic = characteristic(link, s, c);
                if (!link.gatt.setCharacteristicNotification(characteristic, enabled)) return false;
                BluetoothGattDescriptor descriptor = characteristic.getDescriptor(CCCD);
                if (descriptor == null) {
                    final Operation self = this;
                    main.post(new Runnable() {
                        public void run() { synchronized (PerryBluetooth.class) { link.finish(self, 0, null); } }
                    });
                    return true;
                }
                int properties = characteristic.getProperties();
                byte[] value = !enabled ? BluetoothGattDescriptor.DISABLE_NOTIFICATION_VALUE
                    : (properties & BluetoothGattCharacteristic.PROPERTY_NOTIFY) != 0 ? BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                    : BluetoothGattDescriptor.ENABLE_INDICATION_VALUE;
                descriptor.setValue(value);
                return link.gatt.writeDescriptor(descriptor);
            }
        });
    }

    private static void rssi(String address, String id) {
        Link link = links.get(address);
        if (link == null) { emit("done", id, "133", ""); return; }
        link.run(new Operation(link, id) {
            boolean start(Link link) { return link.gatt.readRemoteRssi(); }
        });
    }

    // MARK: Hex

    private static String hex(byte[] bytes) {
        if (bytes == null) return "";
        char[] digits = "0123456789abcdef".toCharArray();
        char[] out = new char[bytes.length * 2];
        for (int n = 0; n < bytes.length; n++) {
            out[n * 2] = digits[(bytes[n] >> 4) & 0xf];
            out[n * 2 + 1] = digits[bytes[n] & 0xf];
        }
        return new String(out);
    }

    private static byte[] unhex(String text) {
        byte[] out = new byte[text.length() / 2];
        for (int n = 0; n < out.length; n++) out[n] = (byte) Integer.parseInt(text.substring(n * 2, n * 2 + 2), 16);
        return out;
    }
}
