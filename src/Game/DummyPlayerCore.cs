using System;

namespace PocketRoles.Game
{
    /// <summary>
    /// ダミーの判定のうち、ゲームの物（PlayerControl・GameData・Unity）を使わない部分。
    /// 試験 tools\GameMasterDummyTests がこのファイルをそのまま取り込みます（ClientHintCore.cs と同じ置き方）。
    /// </summary>
    internal static class DummyPlayerCore
    {
        /// <summary>この MOD が出すダミーの名前の頭。一目でダミーと分かる名前（<c>DummyPlayer.NameFor</c>）。</summary>
        internal const string NamePrefix = "[TEST] ";

        /// <summary>
        /// 「この MOD が出したダミー」か。
        /// 2026-10-03: 本体の練習モード（プラクティス）のダミーにも <c>isDummy</c> が立っているので、<c>isDummy</c> だけでは見分けられません。
        /// 覚えている番号（<paramref name="remembered"/>）か、本体の印（<paramref name="isDummyMark"/>）と [TEST] の名前の**両方**が
        /// そろった時だけ true です。
        ///   - 投票のパッチ（<c>DummyPlayer_VotePatch</c>）は、これが true の体にだけ効かせます（本体のダミーは本体のまま）。
        ///   - /dummy clear（<c>DummyPlayer.RemoveAll</c>）も、覚えている番号のほかはこの印で探します（試合のあと番号を忘れた後の残り）。
        /// 本物の参加者には <c>isDummy</c> が立たないので、[TEST] と名乗っても true になりません。名前の比べは大文字・小文字を区別します。
        /// </summary>
        internal static bool IsOurs(bool remembered, bool isDummyMark, string name)
        {
            if (remembered) return true;
            if (!isDummyMark || name == null) return false;
            return name.StartsWith(NamePrefix, StringComparison.Ordinal);
        }
    }
}
