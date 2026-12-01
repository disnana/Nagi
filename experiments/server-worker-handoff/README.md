# OTP と Rust／Go ワーカーの切替実験

OTP プロセスが同じループバック TCP 接続を保持し、GenServer が別 OS プロセスのワーカーを Port 経由で切り替えます。Nagi 0.3.x のコンパイラ、ランタイム、配布経路から独立した実験です。

Linux で Rust/Cargo と Elixir/OTP を用意し、リポジトリのルートから実行します。外部の Cargo、Hex、Go パッケージは使いません。2番目のコマンドだけ Go ツールチェーンが必要です。

```bash
bash experiments/server-worker-handoff/check.sh
bash experiments/server-worker-handoff/check.sh --with-go
```

各実装はバージョン識別子が異なる2本の実行ファイルにビルドします。ワーカーは stdout に `ready <version>` を送り、stdin の `run <id> echo <payload>` に `reply <id> <version> <payload>` を返します。順序を同期させるテストでは `hold` に `started <id> <version>` を返し、`release <id>` まで応答を保留します。

同じテストを Rust → Rust と、Go を指定した場合は Rust → Go、Go → Rust に適用します。新しいワーカーの起動と ready 応答を確認してから新規処理を振り分けます。旧版の未完了の処理は旧版で完了し、完了後に旧 Port を閉じます。旧版が処理中に新版が終了した場合は、新規処理だけを旧版に戻し、新版に割り当て済みの処理にはエラーを返します。

## 0.4.0 の任意機能に向けた未達条件

既存の Nagi サーバー入口と接続し、対応するハンドラーの契約を決める必要があります。起動・停止・排出の時間上限、キューとメモリの上限、更新や障害を観測する手段を定め、通常の利用経路で検証します。本格 Go SDK、永続化、自動リプレイ、クライアント再接続、旧版退役後の復帰、複数ノードの復旧とスケールは別段階です。
