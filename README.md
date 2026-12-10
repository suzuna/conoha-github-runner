# ConoHa 使い捨て self-hosted runner

GitHub Actions のジョブごとに ConoHa VPS のサーバーを Terraform で立て、self-hosted runner として1ジョブだけ動かし、終わったら消す。このリポジトリにはランナーの定義だけを置き、ジョブは別のリポジトリから呼ぶ。

```
up（GitHub-hosted）   : サーバーを作り、呼び出し側のリポジトリにランナーを登録して、オンラインになるまで待つ
build（self-hosted）  : ConoHa 上で本処理
down（GitHub-hosted） : サーバーを消す
```

## 準備（手作業）

1. ConoHa のコントロールパネルで「VPS」→「API」→「+ ユーザー」から API ユーザーを作る。同じ画面でテナント ID とユーザー ID を控える
2. GitHub で Fine-grained PAT を作る
   - 呼び出し側のリポジトリ：Administration の Read and write（ランナーの登録）
   - このリポジトリ：Contents の Read-only（Terraform の checkout。このリポジトリが public なら不要）
3. age の鍵を作る。秘密鍵はパスワードマネージャーにも保管する（手動で消すときに使う）

   ```bash
   age-keygen -o key.txt
   ```

4. 呼び出し側のリポジトリの Settings → Secrets and variables → Actions に登録する

   Secret の名前は、ConoHa 公式 Provider が読む環境変数の名前（`CONOHAVPS_*`）と同じ。

   | 名前 | 種類 | 値 |
   |---|---|---|
   | `CONOHAVPS_USER_ID` | Secret | API ユーザーのユーザー ID（ユーザー名ではない） |
   | `CONOHAVPS_PASSWORD` | Secret | API ユーザーのパスワード |
   | `CONOHAVPS_TENANT_ID` | Secret | テナント ID |
   | `RUNNER_ADMIN_TOKEN` | Secret | 2 の PAT |
   | `AGE_KEY` | Secret | `key.txt` の中身 |
   | `AGE_PUBLIC_KEY` | Variable | `age1...` で始まる公開鍵 |

   gh を使う場合（値が入っているターミナルで実行する。`--body "$VAR"` ではなくパイプで渡し、値をコマンドの引数に乗せない）

   ```bash
   CALLER=<owner>/<呼び出し側のリポジトリ>
   printf '%s' "$CONOHAVPS_USER_ID"   | gh secret set CONOHAVPS_USER_ID   -R "$CALLER"
   printf '%s' "$CONOHAVPS_PASSWORD"  | gh secret set CONOHAVPS_PASSWORD  -R "$CALLER"
   printf '%s' "$CONOHAVPS_TENANT_ID" | gh secret set CONOHAVPS_TENANT_ID -R "$CALLER"
   gh secret set RUNNER_ADMIN_TOKEN -R "$CALLER"   # 入力を聞かれるので PAT を貼る
   gh secret set AGE_KEY -R "$CALLER" < key.txt
   gh variable set AGE_PUBLIC_KEY -R "$CALLER" --body "$(age-keygen -y key.txt)"
   gh secret list -R "$CALLER"; gh variable list -R "$CALLER"   # Secrets 5つと Variable 1つ
   ```

5. このリポジトリが private のあいだは、Settings → Actions → General → Access で、自分の他のリポジトリからの利用を許可する

   ```bash
   gh api -X PUT repos/<owner>/conoha-github-runner/actions/permissions/access -f access_level=user
   gh api repos/<owner>/conoha-github-runner/actions/permissions/access   # {"access_level":"user"} なら OK
   ```

6. デフォルト以外のフレーバーやイメージを使うなら、下の「フレーバー名とイメージ名」から選ぶ

## 使い方

呼び出し側のリポジトリに、次の3ジョブを書いたワークフローを置く。実行は Actions の画面か gh で。

```bash
gh workflow run <ワークフロー名> -R "$CALLER"
gh run watch -R "$CALLER"
gh run view --log-failed -R "$CALLER"   # 失敗したとき
```

```yaml
jobs:
  up:
    uses: suzuna/conoha-github-runner/.github/workflows/runner-up.yml@main
    with:
      age_public_key: ${{ vars.AGE_PUBLIC_KEY }}
      flavor: g2l-t-c3m2 # 省略可
    secrets:
      CONOHAVPS_USER_ID: ${{ secrets.CONOHAVPS_USER_ID }}
      CONOHAVPS_PASSWORD: ${{ secrets.CONOHAVPS_PASSWORD }}
      CONOHAVPS_TENANT_ID: ${{ secrets.CONOHAVPS_TENANT_ID }}
      RUNNER_ADMIN_TOKEN: ${{ secrets.RUNNER_ADMIN_TOKEN }}

  build:
    needs: up
    runs-on: [self-hosted, "${{ needs.up.outputs.label }}"]
    timeout-minutes: 900 # デフォルトは360分。長いジョブでは必ず書く
    steps:
      - uses: actions/checkout@v7
      - run: ./run-batch.sh

  down:
    needs: [up, build]
    if: always()
    uses: suzuna/conoha-github-runner/.github/workflows/runner-down.yml@main
    secrets:
      CONOHAVPS_USER_ID: ${{ secrets.CONOHAVPS_USER_ID }}
      CONOHAVPS_PASSWORD: ${{ secrets.CONOHAVPS_PASSWORD }}
      CONOHAVPS_TENANT_ID: ${{ secrets.CONOHAVPS_TENANT_ID }}
      RUNNER_ADMIN_TOKEN: ${{ secrets.RUNNER_ADMIN_TOKEN }}
      AGE_KEY: ${{ secrets.AGE_KEY }}
```

`up` の入力

| 入力 | デフォルト | 内容 |
|---|---|---|
| `age_public_key` | （必須） | state を暗号化する age の公開鍵 |
| `flavor` | `g2l-t-c2m1` | フレーバー名 |
| `image` | `vmi-ubuntu-26.04-amd64` | イメージ名 |
| `volume_size` | `100` | ブートボリュームの GB |
| `install_docker` | `false` | Docker を入れるか |
| `runner_repository` | `suzuna/conoha-github-runner` | フォークしたら自分のリポジトリにする（`down` も同じ） |
| `runner_ref` | `main` | `uses` の `@` を変えたら合わせる（`down` も同じ） |

### フレーバー名とイメージ名

`flavor` と `image` は名前で渡す（ID は `up` の中で `scripts/conoha-ids.sh` が引く）。フレーバーはコア数とメモリだけでは決まらない（Linux 用と Windows 用、`-t-` と `-p-` で同じ大きさのものが並んでいる）ので、名前で指定する。

Linux の主なフレーバー（2026-12-10 時点）

| プラン | `flavor` | コア | メモリ |
|---|---|---|---|
| 1GB | `g2l-t-c2m1` | 2 | 1 GB |
| 2GB | `g2l-t-c3m2` | 3 | 2 GB |
| 4GB | `g2l-t-c4m4` | 4 | 4 GB |
| 8GB | `g2l-t-c6m8` | 6 | 8 GB |
| 12GB | `g2l-t-c6m12` | 6 | 12 GB |
| 16GB | `g2l-t-c8m16` | 8 | 16 GB |
| 24GB | `g2l-t-c8m24` | 8 | 24 GB |
| 32GB | `g2l-t-c12m32` | 12 | 32 GB |

- 512MB（`g2l-t-c1m512`）は Ubuntu の最低メモリ（1GB）に届かないので使えないと思われる
- `-t-` のフレーバーを使う。`-p-` は API でのサーバー作成に使えない（「This flavor is can not be used for public API」で拒否される）という報告がある。公式の説明は見つかっていない

イメージ名は Ubuntu 26.04 なら `vmi-ubuntu-26.04-amd64`。

ConoHa 側で変わることがあるので、今使えるフレーバーとイメージの一覧はスクリプトで確かめる。

```bash
export CONOHAVPS_USER_ID=... CONOHAVPS_PASSWORD=... CONOHAVPS_TENANT_ID=...
./scripts/conoha-ids.sh list
```

## 変更するとき

- PR と main への push で `check`（terraform fmt / validate、shellcheck、actionlint）が走る
- Terraform や user_data を変えたら、呼び出し側で `runner_ref` と `uses` の `@` をそのブランチにして動かして確かめる

## 注意

- ランナーを登録する呼び出し側のリポジトリは private にする（public だとフォークからの PR が自分のサーバーで動く）
- 今のところ、強制キャンセルや down の失敗でサーバーが残ることがある。残ったら ConoHa の管理画面で `gha-<run_id>-<attempt>` という名前のサーバー・ボリューム・セキュリティグループを消す
- 再実行は「Re-run all jobs」を使う
