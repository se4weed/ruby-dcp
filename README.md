# ruby-dcp

DCP（Digital Cinema Package）をRubyから読み取るライブラリ。
作品・素材・再生区間を取り出して、自作のシネマサーバーや検査ツールへ渡せます。

```ruby
require 'dcp'

package = DCP.open('/path/to/dcp', verify: true)
composition = package.compositions.first
puts composition.title
puts composition.duration_seconds  # Rational。丸め誤差を入れずに扱う

package.playback_plan(composition.id).each do |segment|
  puts segment.timeline_start
  puts segment.duration_seconds
  puts segment.picture.path
  puts segment.picture.start_seconds
  puts segment.sound&.path
end
```

`require 'ruby-dcp'` も利用できます。

## 導入

Ruby 3.1以上が必要です。REXML、OpenSSL、Base64を利用します。
GitHubから利用できます。

```ruby
# 利用側のGemfile
gem 'ruby-dcp', github: 'se4weed/ruby-dcp', branch: 'main'
```

開発・ビルドする場合:

```sh
git clone https://github.com/se4weed/ruby-dcp.git
cd ruby-dcp
```

続けて依存関係をインストールし、テストとGemのビルドを実行します。

```sh
bundle install
bundle exec rake test
mkdir -p pkg
gem build ruby-dcp.gemspec --output pkg/ruby-dcp-0.1.0.gem
```

## 対応範囲

- SMPTE / InteropのASSETMAP・PKL・CPL。標準的な名前空間を確認し、任意のXMLをDCPとして扱いません。
- ASSETMAPの素材IDからファイルへの解決。URLエスケープ済みの相対パスにも対応。
- PKLのサイズ・SHA-1 / SHA-256ハッシュ、ASSETMAPのチャンク長の確認。
- 複数PKLで共有される素材は、各PKLのサイズ・ハッシュを確認。素材の公開メタデータ属性は最初のPKLの値を返します。
- MainPicture / MainSound / MainSubtitle / MainClosedCaptionの参照と再生区間。
- 複数リール、EntryPoint・Duration・EditRateからの時間計算。時刻は秒単位の`Rational`。
- MainMarkersとCompositionMetadataAssetは`reel.metadata_xml`へ保存。マーカーの意味の解釈は行いません。
- SMPTE KDMの公開情報、RSA-OAEP/SHA-1の復号、コンテンツ鍵の取り出し。

初版は単一ディレクトリ・単一ボリューム・素材ごとに一つのチャンク・オフセット0が対象です。
分割素材、他パッケージへの参照（VF/OVの合成）、3Dや補助メディアは明示的にエラーにします。
字幕は参照・区間のみを扱い、描画はしません。

**動画再生ライブラリではありません。** MXF内のメディアの読み出し・復号、JPEG 2000のデコード、XYZ色変換、音声出力、AV同期、画面表示はメディアバックエンド側の仕事です。
このライブラリは、そのバックエンドへ渡すファイルパス・区間・素材に対応する鍵を取得する部分です。

## パッケージの検査

```ruby
package = DCP.open('/path/to/dcp')
package.standard                 # :smpte / :interop
package.assets                   # UUIDをキーにしたHash
package.asset('urn:uuid:…').path  # UUID単体も可。実際には有効なUUIDを渡す
package.compositions             # CPLごとのComposition
package.composition('…')         # CPL IDで選ぶ

package.validate!                # ファイルの存在、CPLの参照とタイムライン
package.verify!                  # 上記 + PKLサイズ・ハッシュ、ASSETMAP長
```

`DCP.open`だけなら欠損したメディアのメタデータも読めます。
再生計画を作る`playback_plan`、`validate!`、`verify!`は欠損を拒否します。
CPLが複数あるパッケージでは、`playback_plan`へCPL IDを明示します。
`verify!`はメディアをファイル全体として逐次ハッシュ計算し、RAMへ丸ごと読み込みません。
XML署名や証明書の信頼、MXF内部のメディアの正しさを検証する機能ではありません。

### 再生区間

```ruby
track = composition.reels.first.picture
track.asset_id
track.edit_rate        # Rational(24, 1) など
track.intrinsic_duration
track.entry_point      # edit unit単位
track.duration         # edit unit単位
track.start_seconds    # entry_point / edit_rate
track.duration_seconds
track.encrypted?
track.key_id
```

`segment.timeline_start`は上映全体での開始位置、`segment.picture.start_seconds`は素材内の開始位置です。
両者を区別してバックエンドへ渡してください。
映像と音声の長さが異なるリールや、素材の長さを超える区間は拒否します。

## KDMからコンテンツ鍵を取り出す

```ruby
kdm = DCP::KDM.open('/path/to/kdm.xml')
kdm.title
kdm.cpl_id
kdm.recipient_subject
kdm.recipient_issuer
kdm.recipient_serial
kdm.not_before
kdm.not_after
kdm.active_at?(Time.now) # 単純な時刻比較。上映許可の判定ではない

keys = kdm.decrypt(private_key: File.binread('/path/to/private.pem'))
keys.each do |key|
  puts key.id
  puts key.type
  # key.bytes はAES鍵のバイナリ。ログに出さずバックエンドへ渡す
end

composition = package.compositions.first
content_keys = keys.for_composition(composition) # {鍵ID => AES鍵のbytes}
```

KDMだけでは鍵を取り出せません。宛先に対応する秘密鍵が必要です。
`private_key:`はPEM文字列か`OpenSSL::PKey::RSA`、暗号化PEMには`password:`を渡せます。
CPL ID・鍵ID・鍵の種類・有効期間について、公開部分と復号した内容が一致することを確認します。
Interopの旧134バイト形式や、異なる暗号方式は現在非対応です。
鍵オブジェクトの`inspect`はAES鍵を表示しません。`bytes`や`for_composition`の戻り値は秘密情報です。

**KDMのXML署名と証明書チェーンの検証は未実装です。** `signature_verified?`は常に`false`です。
公開情報と復号内容の一致だけでは発行者を認証できません。
期間外でも暗号計算自体は可能です。`active_at?`は開始以上・終了未満の比較に限定しており、上映途中の期限切れなどDCIの運用要件を実装するものではありません。
商用の上映許可判断や、DCI準拠のSecurity Managerとして使う機能ではありません。

## CLI

```sh
bundle exec dcp-info --verify /path/to/dcp
# 未インストールの作業ツリーから
ruby -Ilib exe/dcp-info --verify /path/to/dcp
```

作品・各リールの上映開始位置・素材のパスと区間をJSONで返します。
時間は正確な有理数を文字列（`"1/1"`など）で出力します。
`checksum_verified`はファイルの整合性を確認したことだけを示します。

## テストと実物サンプル

```sh
bundle exec rake test
```

通常のテストは、独自に生成したメタデータと擬似素材、暗号化ブロックを利用し、ネットワークへ接続しません。
擬似素材は有効なMXFや再生できる映像ではありません。

実ファイルによる結合テストも用意しています。

```sh
ruby examples/fetch_reference.rb
bundle exec rake test
ruby -Ilib examples/inspect.rb tmp/reference/smpte
ruby -Ilib exe/dcp-info --verify tmp/reference/interop
```

スクリプトは[libdcpの固定コミット](https://github.com/cth103/libdcp/tree/277f5ff221b073a88111013612d6441928924cbc)から、SMPTE・Interopの実DCPと公開テスト用KDM・秘密鍵（NOT_FOR_PRODUCTION）をダウンロードし、Git blobハッシュを確認します。
実DCPは映像・音声を含む1秒のテストパッケージです。映像や音声を再生するテストではなく、ファイル参照・時間・ハッシュが正しく読めることを確かめます。
KDMの抽出結果は、上流`kdm_test.cc`の期待値と照合しています。
取得前は3本の結合テストをskipし、取得後はネット接続なしで実行できます。

外部データは`tmp/reference`へ保存し、ライセンス（GPL）も同じ場所へ保存します。
このgemの配布物には外部データ・外部秘密鍵を含めません。独自に記述した本ライブラリのライセンスはMITです。

## 主な例外

- `DCP::InvalidXML`：XMLや必須フィールドが不正。
- `DCP::InvalidPackage`：参照・区間・パッケージ構成が不正。
- `DCP::UnsupportedFormat`：名前空間・素材の形式・チャンク等が対応範囲外。
- `DCP::MissingAsset`：ファイル・素材・コンテンツ鍵が不足。
- `DCP::IntegrityError`：サイズやチェックサムが不一致。
- `DCP::DecryptionError`：KDM復号失敗、公開部分と復号内容の不一致。

パッケージ外へのパストラバーサル・シンボリックリンク、XMLのDTDは拒否します。
全ての例外は`DCP::Error`を継承しています。ファイル読取時のOSエラーはAPIにより`SystemCallError`が返る場合もあります。

## 開発上の次の接続先

このライブラリの`playback_plan`を受け取り、MXFのメディアアクセスと映像・音声の出力を行うバックエンドをつなぐと、Ruby Cinemaの再生実装へ進めます。
