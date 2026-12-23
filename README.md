# scrcpy-obs-direct

scrcpyのウィンドウを出さず、Android画面と音声をOBSへ直接入れる小さなアプリです。

## ダウンロード

1. このページ右側（スマホでは下の方）の「Releases」から最新版を開く
2. `scrcpy-obs-direct.zip` をダウンロードする
3. zipを展開する（`scrcpy-obs-direct` フォルダができる）

展開したフォルダがそのままアプリ一式です。フォルダ名は好きに変えて大丈夫です。

## 必要なもの

- [scrcpy](https://github.com/Genymobile/scrcpy/releases) 5.0.1（adb.exeとscrcpy-serverがあるフォルダ）
- [GStreamer](https://gstreamer.freedesktop.org/download/) MinGW版ランタイム
- OBS Studio + [obs-gstreamer](https://github.com/fzwoch/obs-gstreamer)プラグイン
  - GStreamerの`bin`フォルダ（例: `C:\Program Files\gstreamer\1.0\mingw_x86_64\bin`）をWindowsの環境変数`PATH`に追加し、OBSを再起動すること。追加しないとプラグインが読み込まれず、GStreamer Sourceが表示されない場合がある
- Android端末のUSBデバッグ許可

## 使い方

1. このフォルダを好きな場所に置く
   - scrcpy一式をこのフォルダの中へ移動してもよい
     （例: `scrcpy-obs-direct\scrcpy\adb.exe`、
      `scrcpy-obs-direct\scrcpy-win64-v5.0.1\scrcpy-win64-v5.0.1\adb.exe`、
      または直下に `adb.exe` と `scrcpy-server`）
   - フォルダ内のscrcpyがDownloadsより優先される
2. `check.bat` をダブルクリックして、scrcpy・GStreamer・端末が見つかるか確認する
3. 見つからない場合は `config.txt` にパスを書く
   - 例: `ScrcpyDir=C:\path\to\scrcpy-win64-v5.0.1\scrcpy-win64-v5.0.1`
   - 例: `GstLaunch=C:\Program Files\gstreamer\1.0\mingw_x86_64\bin\gst-launch-1.0.exe`
   - 端末が複数ある場合は `Serial=...` も書く
4. OBSで映像用と音声用に別々のGStreamer Sourceを作る（映像と音声を1つのPipelineにまとめない）
   - 映像Pipeline: `obs/video_pipeline.txt`
   - モニター用音声Pipeline: `obs/audio_pipeline.txt`（生PCM/L16・UDP 5008）。音声モニタリングは「モニターのみ」
   - 録画用音声Pipeline: `obs/audio_recording_pipeline.txt`（Opus・UDP 5010）。音声モニタリングはオフ
   - どれも「Stop pipeline when hidden」のチェックを外す
5. OBSを表示した状態で `start.bat` をダブルクリックする
   - 無線adbで使う場合は `start-wireless.bat`
   - `start.bat` はUSB優先、無ければ無線adbを自動選択
   - デバッグ可能な端末が複数ある場合は番号で選ぶ（Enterで既定の端末）
6. 終了は送信側ウィンドウを閉じる

## 設定

`config.txt` で変更できます。

- `VideoBitRate`: 既定16000000
- `MaxFps`: 既定60（0で指定なし。外すと悪化したため60推奨）
- `VideoRtpPort`: 既定5006
- `AudioRtpPort`: 既定5008

ポートを変えた場合はOBS側Pipelineのportも合わせてください。

## 注意

- 映像側にrtpjitterbufferを入れるとスロー再生と周期的な飛びが出ます。映像はなし、音声だけ200msが正解です。
- フレーム欠けは端末側の描画＋キャプチャ負荷が限界を超えると起きます。高設定で欠ける場合は中設定にするか、Escrcpy＋Lossless Scaling生成を使ってください。
- cleanup目的で `adb kill-server` はしないでください。USB認識が不安定になることがあります。

無線adb端末が複数ある場合は `config.txt` の `SerialContains` に使いたい端末のシリアル一部を書いてください。

録画音声はOpus送信＋受信latency=500版で確認済み。OBS音声ソースは「Sync appsink to clock (audio)」オン、「Disable buffering in OBS」「Drop audio when sink is not fast enough」オンで確認した。

音声は二系統：生PCM/L16（UDP 5008、`obs/audio_pipeline.txt`）をモニターのみ、Opus（UDP 5010、`obs/audio_recording_pipeline.txt`）を録画用（モニタリングオフ）にする。
