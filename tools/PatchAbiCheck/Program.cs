// PatchAbiCheck — MOD の Harmony パッチ先に「64bit で壊れる引数」が無いかを見る（2026-10-01）。
//
// なぜ要るか:
//   Among Us 2026.9.29 で本体が 64bit になった。x64 の Windows では、1・2・4・8 バイトの構造体は
//   「値のまま」レジスタで渡る。ところが Il2CppInterop は、ラッパーのクラスになった構造体
//   （Il2CppSystem.ValueType を継ぐクラス。Il2CppSystem.Nullable<T> など）を、パッチの入口で
//   「構造体へのポインタ」として読む。値をポインタだと思って読むので、ゲーム本体の中で例外が出て、
//   そのままゲームごと落ちる（2026-10-01: LogicRoleSelectionNormal.AssignRolesForTeam の
//   Nullable<RoleTypes> で、試合を始めるたびに落ちていた。32bit の時は落ちなかった）。
//   パッチ側で引数を書かなくても、入口の変換は全部の引数に対して起きるので、パッチ先ごと避けるしかない。
//
// 見ること:
//   PocketRoles.dll の [HarmonyPatch] が指す本体のメソッドの、引数と戻り値。
//   ラッパーのクラスになった構造体が「値渡し」で入っていたら止める（ref / out / ポインタは問題ない）。
//   8 バイトより大きいと分かっている物（その時はポインタで渡るので正しく動く）は、下の Larger に理由を付けて足す。
//
// 使い方: PatchAbiCheck [ゲームのフォルダ] [PocketRoles.dll]
//   既定: ..\Among Us PocketRoles と bin\PocketRoles.dll（リポジトリのフォルダから見て）。終了コード 0 = 問題なし、1 = 見つかった、2 = 読めない
using Mono.Cecil;

Console.OutputEncoding = System.Text.Encoding.UTF8;

// 8 バイトより大きいので、x64 でもポインタで渡る（＝正しく動く）構造体。足す時は理由を必ず書く。
var Larger = new Dictionary<string, string>
{
    ["InnerNet.GameListing"] = "部屋一覧の 1 件。文字列（8 バイトのポインタ）と数値を何個も持つので 8 バイトを超える",
};

string repo = Directory.GetCurrentDirectory();
string game = args.Length > 0 ? args[0] : Path.GetFullPath(Path.Combine(repo, "..", "Among Us PocketRoles"));
string dll = args.Length > 1 ? args[1] : Path.Combine(repo, "bin", "PocketRoles.dll");
string interop = Path.Combine(game, "BepInEx", "interop"), core = Path.Combine(game, "BepInEx", "core");
foreach (var p in new[] { dll, interop, core })
    if (!File.Exists(p) && !Directory.Exists(p)) { Console.WriteLine("見つかりません: " + p); return 2; }

var res = new DefaultAssemblyResolver();
res.AddSearchDirectory(interop); res.AddSearchDirectory(core); res.AddSearchDirectory(Path.GetDirectoryName(dll));
var mod = AssemblyDefinition.ReadAssembly(dll, new ReaderParameters { AssemblyResolver = res }).MainModule;

bool WrapperStruct(TypeReference t, out string name)
{
    name = null;
    if (t.IsByReference || t.IsPointer || t.IsGenericParameter || t.IsArray) return false;
    TypeDefinition d;
    try { d = t.Resolve(); } catch (Exception) { return false; }
    if (d == null || d.IsValueType) return false;   // 本物の struct（blittable）は値のまま正しく渡る
    for (var b = d.BaseType; b != null;)
    {
        if (b.FullName == "Il2CppSystem.ValueType") { name = d.FullName; return true; }
        TypeDefinition bd;
        try { bd = b.Resolve(); } catch (Exception) { break; }
        if (bd == null) break;
        b = bd.BaseType;
    }
    return false;
}

int checkedCount = 0, bad = 0, unknown = 0;
foreach (var type in mod.GetTypes())
{
    var attrs = type.CustomAttributes.Where(a => a.AttributeType.Name == "HarmonyPatch")
        .Concat(type.Methods.SelectMany(m => m.CustomAttributes.Where(a => a.AttributeType.Name == "HarmonyPatch"))).ToList();
    if (attrs.Count == 0) continue;
    TypeReference target = null; string name = null; TypeReference[] argTypes = null;
    foreach (var a in attrs)
        foreach (var ca in a.ConstructorArguments)
        {
            if (ca.Value is TypeReference tr) target = tr;
            else if (ca.Value is string s) name = s;
            else if (ca.Value is CustomAttributeArgument[] arr && arr.All(x => x.Value is TypeReference)) argTypes = arr.Select(x => (TypeReference)x.Value).ToArray();
        }
    // TargetMethod() で先を決めるパッチ（MOD 自身のメソッドに付ける物）は、本体の型を指さないので対象外
    if (target == null && name == null && type.Methods.Any(m => m.Name == "TargetMethod")) continue;
    if (target == null || name == null) { Console.WriteLine($"  ?  {type.FullName}: パッチ先が読めません"); unknown++; continue; }
    var td = target.Resolve();
    if (td == null) { Console.WriteLine($"  ?  {type.FullName}: {target.FullName} が見つかりません"); unknown++; continue; }
    if (td.Module.Assembly.Name.Name == mod.Assembly.Name.Name) continue;   // MOD 自身の型
    IEnumerable<MethodDefinition> cands = td.Methods.Where(m => m.Name == name);
    if (!cands.Any()) { var prop = td.Properties.FirstOrDefault(x => x.Name == name); if (prop?.GetMethod != null) cands = new[] { prop.GetMethod }; }
    if (argTypes != null) cands = cands.Where(m => m.Parameters.Count == argTypes.Length && m.Parameters.Select(x => x.ParameterType.FullName).SequenceEqual(argTypes.Select(x => x.FullName)));
    var list = cands.ToList();
    if (list.Count == 0) { Console.WriteLine($"  ?  {type.FullName}: {td.FullName}.{name} が見つかりません"); unknown++; continue; }
    foreach (var m in list)
    {
        checkedCount++;
        var why = new List<string>();
        foreach (var p in m.Parameters)
            if (WrapperStruct(p.ParameterType, out var n) && !Larger.ContainsKey(n)) why.Add($"引数 {p.Name}: {n}");
        if (WrapperStruct(m.ReturnType, out var rn) && !Larger.ContainsKey(rn)) why.Add($"戻り値: {rn}");
        if (why.Count == 0) continue;
        bad++;
        Console.WriteLine($"  NG  {td.FullName}.{m.Name}  ← {type.FullName}");
        foreach (var w in why) Console.WriteLine("        " + w);
    }
}
Console.WriteLine();
Console.WriteLine($"パッチ先 {checkedCount} 個を見ました。NG {bad} 個・読めない {unknown} 個");
if (bad > 0)
{
    Console.WriteLine("NG のパッチ先は、64bit のゲームでは呼ばれた時にゲームごと落ちます。そのメソッドにはパッチを付けず、");
    Console.WriteLine("中で呼ばれる別のメソッドか、呼んでいる側に付け替えてください（8 バイトより大きいと確かめた構造体だけは、理由を付けて Larger に足せます）。");
    return 1;
}
return unknown > 0 ? 2 : 0;
