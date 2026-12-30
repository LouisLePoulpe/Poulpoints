/// When, and by which device, a value was written. The counter keeps the order
/// right even when a device's clock is wrong or stands still.
class Stamp implements Comparable<Stamp> {
  const Stamp(this.ms, this.n, this.device);

  factory Stamp.parse(String s) {
    final p = s.split('.');
    return Stamp(int.parse(p[0]), int.parse(p[1]), p[2]);
  }

  static const zero = Stamp(0, 0, '');

  final int ms;
  final int n;
  final String device;

  Stamp by(String device) => Stamp(ms, n, device);

  bool operator >(Stamp o) => compareTo(o) > 0;

  @override
  int compareTo(Stamp o) {
    if (ms != o.ms) return ms.compareTo(o.ms);
    if (n != o.n) return n.compareTo(o.n);
    return device.compareTo(o.device);
  }

  @override
  bool operator ==(Object o) => o is Stamp && compareTo(o) == 0;

  @override
  int get hashCode => Object.hash(ms, n, device);

  @override
  String toString() => '$ms.$n.$device';
}
