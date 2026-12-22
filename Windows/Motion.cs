using System.Numerics;
using System.Buffers.Binary;

namespace Triki;

internal record struct Sample(bool Down, Vector3 Spin, Vector3 Accel);

internal sealed class Decoder
{
    readonly List<byte> buffer = [];
    public IEnumerable<Sample> Read(byte[] data)
    {
        buffer.AddRange(data);
        while (buffer.Count >= 2)
        {
            if (buffer[0] != 0x22 || buffer[1] > 1) { buffer.RemoveAt(0); continue; }
            if (buffer.Count < 14) yield break;
            var frame = buffer.GetRange(0, 14).ToArray();
            buffer.RemoveRange(0, 14);
            short Word(int offset) => BinaryPrimitives.ReadInt16LittleEndian(frame.AsSpan(offset));
            Vector3 Vec(int i) => new(Word(i), Word(i + 2), Word(i + 4));
            yield return new(frame[1] == 1, Vec(2) * .07f, Vec(8) / 2048);
        }
    }
}

internal enum Command { None, Open, Move, Select, Close, Double, Strong, Single, Direct, Alternate }
internal sealed class Motion
{
    public static int VisibleItems(int count, int index) => Math.Min(count - index / 8 * 8, 8);
    public double Travel { get; private set; }
    public double Fraction => angle;
    public bool Active { get; private set; }
    public bool Pressed { get; private set; }
    public float Impact { get; private set; }
    public int Steps { get; private set; }
    double pressAt, lastActivity, lastClick = -10, blockUntil, turnAfter, candidate, flipped;
    bool consumed, engaged, turned, initialized;
    double distance, lastSpin = -1;
    public bool Pending => lastClick >= 0;
    void ClearSpin() { distance = 0; prior = 0; engaged = turned = false; }
    int changes;
    double angle;
    float prior, face, peak;
    Vector3 gravity, bias;
    bool turning;

    public void Start(double now)
    {
        ClearSpin(); Active = true; lastActivity = now; angle = prior = 0; flipped = 0;
        face = gravity.Z; lastClick = -10; consumed = Pressed;
    }
    public void Close(double now)
    {
        ClearSpin(); Active = false; consumed = Pressed; blockUntil = now + .45; lastClick = -10;
    }
    public void ArmDial(double now) => blockUntil = now;

    public Command Feed(Sample s, double now, Config config, bool volume, Bindings? profile = null)
    {
        if (!initialized) { initialized = true; blockUntil = now + .6; }
        Travel = 0;
        if (!Pressed && !s.Down && Pending && now - lastClick >= .36)
        {
            lastClick = -10;
            return Command.Single;
        }
        float impact = Math.Abs(s.Accel.Length() - 1);
        if (impact < .25f) gravity = Vector3.Lerp(gravity, Vector3.Normalize(s.Accel), .14f);
        if (s.Spin.Length() < 4 && impact < .08f) bias = Vector3.Lerp(bias, s.Spin, .025f);
        if (s.Down || Pressed) peak = Math.Max(peak, impact);
        if (s.Down != Pressed)
        {
            if (changes++ == 0) { candidate = now; if (s.Down) peak = impact; return Command.None; }
            changes = 0; Pressed = s.Down; lastActivity = now; prior = 0;
            if (Pressed) { ClearSpin(); pressAt = candidate; consumed = false; }
            else
            {
                Impact = peak; turnAfter = now + .09;
                bool moved = turned; ClearSpin();
                if (moved) { lastClick = -10; return Command.None; }
                if (consumed) { consumed = false; return Command.None; }
                double duration = candidate - pressAt;
                if (Active) { Close(now); return duration < 1 ? Command.Select : Command.Close; }
                if (duration >= config.Hold) { Start(now); return Command.Open; }
                if (duration >= .6 || pressAt < blockUntil) { lastClick = -10; return Command.None; }
                if ((profile?.Strong ?? config.Strong) != null && peak >= config.Threshold) { Close(now); return Command.Strong; }
                if ((profile?.Twice ?? config.Double) != null && pressAt - lastClick < .36) { Close(now); return Command.Double; }
                if ((profile?.Twice ?? config.Double) == null) return Command.Single;
                lastClick = now;
            }
        }
        else changes = 0;
        if (Pressed)
        {
            if (!Active && !consumed && !Pending && profile?.Held != null && now - pressAt > .08 && (turned || now - pressAt < config.Hold))
            {
                var command = Direct(s, now, config, impact);
                if (turned) return command;
            }
            if (!consumed && !Active && now - pressAt >= config.Hold) { Start(now); return Command.Open; }
            if (!consumed && Active && now - pressAt >= 1) { Close(now); return Command.Close; }
            return Command.None;
        }
        if (!Active) return profile == null ? Command.None : Direct(s, now, config, impact);
        if (now - lastActivity > (volume ? config.Timeout : 18)) { Close(now); return Command.Close; }
        if (config.Flip && gravity.Z * face < -.4)
        {
            if (flipped == 0) flipped = now;
            if (now - flipped > .24) { Close(now); return Command.Close; }
            return Command.None;
        }
        flipped = 0;
        Travel = Measure(s, now, config, impact);
        if (Travel == 0) return Command.None;
        lastActivity = now;
        angle += Travel;
        if (Math.Abs(angle) < .68) return Command.None;
        Steps = (int)Math.Round(angle); angle -= Steps;
        return Command.Move;
    }
    Command Direct(Sample sample, double now, Config config, float impact)
    {
        if (now < blockUntil) return Command.None;
        if (now - lastSpin > .22) { prior = 0; engaged = false; distance = 0; }
        var amount = Measure(sample, now, config, impact);
        if (prior != 0) lastSpin = now;
        if (amount == 0) return Command.None;
        if (!engaged)
        {
            distance += amount;
            if (Math.Abs(distance * config.Degrees) < (Pressed ? 12 : 8)) return Command.None;
            engaged = true; lastClick = -10; amount = distance;
            if (Pressed) turned = true;
        }
        Travel = amount;
        return Pressed ? Command.Alternate : Command.Direct;
    }
    double Measure(Sample s, double now, Config config, float impact)
    {
        Vector3 spin = s.Spin - bias;
        float rate = Vector3.Dot(spin, Vector3.Normalize(gravity)) * (config.Reverse ? 1 : -1);
        if (now < turnAfter || Math.Abs(gravity.Z) < .42 || impact > .55 || Math.Abs(rate) < Math.Max(5, spin.Length() * .56))
        { prior = 0; return 0; }
        if (prior * rate <= 0) { prior = rate; turning = false; return 0; }
        double increment = (rate + (turning ? 0 : prior)) / (52d * config.Degrees);
        prior = rate; turning = true;
        return increment;
    }
}

// Keep the pointer continuous even when the audio endpoint updates in coarse steps.
internal sealed class VolumeMotion(float initial, int items, int step)
{
    public double Position { get; private set; } = Math.Clamp(initial, 0, 1);
    public int Level { get; private set; } = (int)Math.Round(initial * 100, MidpointRounding.AwayFromZero);

    public void Turn(double travel)
    {
        Position = Math.Clamp(Position + travel / items, 0, 1);
        double delta = Position * 100 - Level;
        if (Position <= .000001) Level = 0;
        else if (Position >= .999999) Level = 100;
        else Level += Math.Sign(delta) * (int)((Math.Abs(delta) + .000001) / step) * step;
    }
}
