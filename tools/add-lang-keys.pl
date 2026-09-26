#!/usr/bin/perl
# tools/add-lang-keys.pl — lang/ja.json・en.json・zh-CN.json に、キーを並び順のまま足します。
#
#   perl -CSD tools/add-lang-keys.pl <データファイル>
#
# データファイルの形（UTF-8・タブ区切り。# で始まる行と空行は飛ばします）:
#   <キー><TAB><ja><TAB><en><TAB><zh-CN>
#
# 決まり:
#   - 3 言語ぜんぶ足せたときだけ保存します。1 つでも失敗したら**何も書きません**。
#   - すでにあるキーは飛ばします（上書きしません）。
#   - BOM は付けません（このリポジトリの lang/*.json は BOM なし UTF-8 です）。
#   - 行の終わりはファイルに合わせます（今の lang/*.json と同じにします）。
use utf8;
use strict;
use warnings;
use Encode qw(decode);
use File::Basename qw(dirname);
binmode(STDOUT, ":encoding(UTF-8)");
@ARGV = map { utf8::is_utf8($_) ? $_ : decode("UTF-8", $_) } @ARGV;

my $データ = shift or die "データファイルを指定してください\n";
my $here = dirname(__FILE__);
my $repo = "$here/..";

# ---- データを読む ----------------------------------------------------------

open(my $d, "<:encoding(UTF-8)", $データ) or die "開けません: $データ\n";
my (@順, %値);
while (my $行 = <$d>) {
    chomp $行;
    $行 =~ s/\r$//;
    next if $行 =~ /^\s*$/ || $行 =~ /^\s*#/;
    my @c = split(/\t/, $行, -1);
    die "列が 4 つありません: $行\n" unless @c == 4;
    my ($k, $ja, $en, $zh) = @c;
    die "キーが空です\n" if $k eq '';
    die "空の文があります: $k\n" if $ja eq '' || $en eq '' || $zh eq '';
    push @順, $k;
    $値{$k} = { 'ja' => $ja, 'en' => $en, 'zh-CN' => $zh };
}
close $d;
die "データがありません\n" unless @順;
printf("  データ: %d キー\n", scalar @順);

# ---- JSON の文字にする -----------------------------------------------------

sub j {
    my $s = shift;
    my $bs = chr(92);
    $s =~ s/\Q$bs\E/$bs$bs/g;
    $s =~ s/"/$bs"/g;
    $s =~ s/\n/${bs}n/g;
    $s =~ s/\t/${bs}t/g;
    $s;
}

# ---- 1 つの言語ファイルに足す ----------------------------------------------

sub 足す {
    my ($lang) = @_;
    my $path = "$repo/lang/$lang.json";
    open(my $f, "<:raw", $path) or die "開けません: $path\n";
    local $/; my $raw = <$f>; close $f;
    die "$lang.json に BOM があります（このリポジトリは BOM なしです）\n" if $raw =~ /^\xEF\xBB\xBF/;
    my $crlf = ($raw =~ /\r\n/) ? 1 : 0;
    my $text = decode("UTF-8", $raw);
    my @l = split(/\n/, $text, -1);
    for (@l) { s/\r$// }

    my %ある;
    for my $行 (@l) { $ある{$1} = 1 if $行 =~ /^\s*"((?:[^"\\]|\\.)*)"\s*:/ }

    my @足す = grep { !$ある{$_} } @順;
    if (!@足す) { printf("  %-8s すでに全部あります\n", $lang); return undef }

    my @出;
    my %のこり = map { $_ => 1 } @足す;
    for my $i (0 .. $#l) {
        my $行 = $l[$i];
        if ($行 =~ /^\s*"((?:[^"\\]|\\.)*)"\s*:/) {
            my $ここ = $1;
            # このキーより前に入るものを、先に出す
            for my $k (@足す) {
                next unless $のこり{$k};
                next unless ($k cmp $ここ) < 0;
                push @出, '  "' . j($k) . '": "' . j($値{$k}{$lang}) . '",';
                delete $のこり{$k};
            }
        }
        push @出, $行;
    }
    # どのキーより後ろに来るものは、最後の項目の後ろに入れる
    if (%のこり) {
        my $last = -1;
        for my $i (0 .. $#出) { $last = $i if $出[$i] =~ /^\s*"((?:[^"\\]|\\.)*)"\s*:/ }
        die "$lang.json: 項目が 1 つもありません\n" if $last < 0;
        # 最後の項目の行末にコンマが無ければ足す
        $出[$last] .= ',' unless $出[$last] =~ /,\s*$/;
        my @あと;
        for my $k (@足す) {
            next unless $のこり{$k};
            push @あと, '  "' . j($k) . '": "' . j($値{$k}{$lang}) . '",';
        }
        $あと[-1] =~ s/,$// if @あと;
        splice(@出, $last + 1, 0, @あと);
    }

    my $新 = join($crlf ? "\r\n" : "\n", @出);
    printf("  %-8s %d キーを足しました（%d 行 → %d 行）\n", $lang, scalar @足す, scalar @l, scalar @出);
    return { path => $path, text => $新 };
}

# ---- 3 言語ぜんぶ作れたときだけ書く ----------------------------------------

my @結果;
for my $lang ('ja', 'en', 'zh-CN') {
    my $r = 足す($lang);
    push @結果, $r if $r;
}
if (!@結果) { print "\n  直す所はありませんでした\n"; exit 0 }
if (@結果 != 3) { die "\n  3 言語そろって足せないので、何も書きません（" . scalar(@結果) . " 言語ぶんしかできませんでした）\n" }

for my $r (@結果) {
    open(my $o, ">:raw", $r->{path}) or die "書けません: $r->{path}\n";
    print $o Encode::encode("UTF-8", $r->{text});
    close $o;
}
print "\n  3 言語とも書きました\n";
