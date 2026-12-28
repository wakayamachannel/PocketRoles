using System;
using System.Collections.Generic;
using System.Reflection;
using System.Text;
using HarmonyLib;
using Hazel;
using Il2CppInterop.Runtime.InteropTypes.Arrays;
using InnerNet;
using PocketRoles.Core;

namespace PocketRoles.Net
{
    /// <summary>
    /// Investigation aid ([Diagnostics] WireLog): every packet this client hands to the connection
    /// (InnerNetClient.SendOrDisconnect) and every root message it receives (InnerNetClient.HandleMessage).
    /// Log timing, message types and sizes only. Never copy payloads or log packet contents, player details,
    /// disconnect text or exception messages. Unreliable Data-only packets (movement) are counted instead;
    /// the last few summaries are logged on disconnect. Nothing here changes behaviour; off by default.
    /// v0.5.5: the send / receive hooks below also feed <see cref="LagLog"/> (wire RTT, server line, lag log), which
    /// runs whatever WireLog says.
    /// </summary>
    public static class WireLog
    {
        private static bool Enabled => Options.WireLog;

        private static readonly Dictionary<byte, string> RootTags = new Dictionary<byte, string>();
        private static bool _tagsLoaded;
        private static readonly string[] InnerTags = { "?", "Data", "RPC", "?", "Spawn", "Despawn", "SceneChange", "Ready", "ChangeSettings", "ConsoleDeclareClientPlatform", "ClientInfo", "ReportPlayer", "SetClientReady", "ClientInfoV2" };

        private static readonly Queue<string> _unreliable = new Queue<string>();
        private static int _unreliableSends, _unreliableRecvs;
        private static float _nextSummary;

        private static void Load()
        {
            if (_tagsLoaded) return;
            _tagsLoaded = true;
            try
            {
                foreach (var p in typeof(Tags).GetProperties(BindingFlags.Public | BindingFlags.Static))
                {
                    if (p.PropertyType != typeof(byte)) continue;
                    try { RootTags[(byte)p.GetValue(null)] = p.Name; } catch (Exception) { }
                }
            }
            catch (Exception) { PocketRolesPlugin.Logger.LogWarning("WireLog: Tags unavailable"); }
        }

        /// <summary>"HH:mm:ss.fff 123.456s" (wall clock + realtimeSinceStartup); also used by LagLog and the hotkey log lines.</summary>
        internal static string Stamp()
        {
            return DateTime.Now.ToString("HH:mm:ss.fff") + " " + UnityEngine.Time.realtimeSinceStartup.ToString("0.000") + "s";
        }

        private static void Log(string line)
        {
            try { PocketRolesPlugin.Logger.LogInfo("Wire: " + line); } catch (Exception) { }
        }

        private static void Remember(string line)
        {
            lock (_unreliable)
            {
                _unreliable.Enqueue(line);
                while (_unreliable.Count > 6) _unreliable.Dequeue();
            }
        }

        // ------------------------------------------------------------------ hooks

        /// <summary>SendOrDisconnect prefix: the writer holds the Hazel header and 1..n root messages.</summary>
        internal static void OnSend(MessageWriter msg)
        {
            if (!Enabled || msg == null) return;
            Load();
            var b = msg.Buffer;
            int size = b == null ? 0 : Math.Min(msg.Length, b.Length);
            if (size <= 0) { Log($"{Stamp()} SEND empty"); return; }
            int pos;
            string kind;
            if (b[0] == 1 && size >= 3) { kind = "R"; pos = 3; }
            else if (b[0] == 0) { kind = "U"; pos = 1; }
            else { Log($"{Stamp()} SEND other len={size}"); return; }
            var sb = new StringBuilder();
            bool dataOnly = true;
            while (size - pos >= 3)
            {
                int len = b[pos] | (b[pos + 1] << 8);
                byte tag = b[pos + 2];
                int body = pos + 3;
                if (len > size - body) { dataOnly = false; break; }
                if (sb.Length > 0) sb.Append(" || ");
                sb.Append(DescribeRoot(tag, b, body, body + len, ref dataOnly));
                pos = body + len;
            }
            string line = $"{Stamp()} SEND {kind} len={size} {sb}";
            if (kind == "U" && dataOnly)
            {
                _unreliableSends++;
                Remember(line);
                Summary();
                return;
            }
            Log(line);
        }

        /// <summary>HandleMessage prefix: one root message (reader.Tag) whose body is Buffer[Offset..Offset+Length).</summary>
        internal static void OnRecv(MessageReader reader, SendOption option)
        {
            if (!Enabled || reader == null) return;
            Load();
            byte tag = reader.Tag;
            var b = reader.Buffer;
            int off = reader.Offset;
            if (b == null || off < 0 || off > b.Length) return;
            int len = Math.Min(reader.Length, b.Length - off);
            if (len < 0) return;
            bool dataOnly = true;
            string desc = DescribeRoot(tag, b, off, off + len, ref dataOnly);
            string line = $"{Stamp()} RECV {(option == SendOption.Reliable ? "R" : "U")} len={len} {desc}";
            if (option != SendOption.Reliable && dataOnly)
            {
                _unreliableRecvs++;
                Remember(line);
                Summary();
                return;
            }
            Log(line);
        }

        internal static void OnDisconnect(DisconnectReasons reason)
        {
            if (!Enabled) return;
            Log($"{Stamp()} DISCONNECT reason={reason}");
            string[] last;
            lock (_unreliable) last = _unreliable.ToArray();
            foreach (var l in last) Log("  last unreliable | " + l);
        }

        internal static void OnPlayerJoined(AmongUsClient client, ClientData data)
        {
            if (!Enabled || client == null || data == null) return;
            Log($"{Stamp()} OnPlayerJoined");
        }

        private static void Summary()
        {
            float now = UnityEngine.Time.realtimeSinceStartup;
            if (now < _nextSummary) return;
            _nextSummary = now + 5f;
            Log($"{Stamp()} unreliable Data-only packets so far: sent {_unreliableSends}, received {_unreliableRecvs}");
        }

        // ------------------------------------------------------------------ decoding

        private static string RootName(byte tag)
        {
            return RootTags.TryGetValue(tag, out var n) ? n : ("Tag" + tag);
        }

        private static string DescribeRoot(byte tag, Il2CppStructArray<byte> b, int pos, int end, ref bool dataOnly)
        {
            string name = RootName(tag);
            var sb = new StringBuilder();
            sb.Append(name).Append('(').Append(tag).Append(") len=").Append(end - pos);
            if ((name != "GameData" && name != "GameDataTo" && name != "PackedGameDataTo") || end - pos < 4)
            {
                dataOnly = false;
                return sb.ToString();
            }

            // Skip the game ID and optional packed recipient. Only inspect inner framing.
            pos += 4;
            if (name != "GameData")
            {
                int bytes = 0;
                while (true)
                {
                    if (pos >= end || bytes++ >= 5) { dataOnly = false; return sb.ToString(); }
                    if ((b[pos++] & 0x80) == 0) break;
                }
            }
            sb.Append(" [");
            int count = 0;
            while (end - pos >= 3)
            {
                int len = b[pos] | (b[pos + 1] << 8);
                byte inner = b[pos + 2];
                pos += 3;
                if (len > end - pos) { dataOnly = false; break; }
                if (count++ > 0) sb.Append("; ");
                sb.Append(inner < InnerTags.Length ? InnerTags[inner] : "?").Append('(').Append(inner).Append(") len=").Append(len);
                if (inner != 1) dataOnly = false;
                pos += len;
            }
            if (count == 0 || pos != end) dataOnly = false;
            return sb.Append(']').ToString();
        }
    }

    [HarmonyPatch(typeof(InnerNetClient), nameof(InnerNetClient.SendOrDisconnect))]
    internal static class WireLog_SendOrDisconnectPatch
    {
        private static void Prefix(MessageWriter msg)
        {
            LagLog.OnSend(msg);   // always on, catches its own errors
            try { WireLog.OnSend(msg); }
            catch (Exception) { PocketRolesPlugin.Logger.LogWarning("WireLog send: unavailable"); }
        }
    }

    [HarmonyPatch(typeof(InnerNetClient), nameof(InnerNetClient.HandleMessage))]
    internal static class WireLog_HandleMessagePatch
    {
        private static void Prefix(MessageReader reader, SendOption sendOption)
        {
            LagLog.OnRecv(reader, sendOption);   // always on, catches its own errors
            try { WireLog.OnRecv(reader, sendOption); }
            catch (Exception) { PocketRolesPlugin.Logger.LogWarning("WireLog recv: unavailable"); }
        }
    }

    [HarmonyPatch(typeof(InnerNetClient), nameof(InnerNetClient.HandleDisconnect))]
    internal static class WireLog_HandleDisconnectPatch
    {
        private static void Prefix(DisconnectReasons reason)
        {
            try { WireLog.OnDisconnect(reason); }
            catch (Exception) { PocketRolesPlugin.Logger.LogWarning("WireLog disconnect: unavailable"); }
        }
    }

    [HarmonyPatch(typeof(AmongUsClient), nameof(AmongUsClient.OnPlayerJoined))]
    internal static class WireLog_OnPlayerJoinedPatch
    {
        private static void Prefix(AmongUsClient __instance, ClientData data)
        {
            try { WireLog.OnPlayerJoined(__instance, data); }
            catch (Exception) { PocketRolesPlugin.Logger.LogWarning("WireLog join: unavailable"); }
        }
    }
}
