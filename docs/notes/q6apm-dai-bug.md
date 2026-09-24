# q6apm-dai: ALSA capture/playback defects (SC7280 Galaxy Book3 Go)

Kernel tree: `/root/kernel` in container `kernelbuild`, at **Linux 7.3-rc3**
(`git log` shows one commit, `fd73f4a66 Linux 7.3-rc3`; no per-file history).
`git status`: **`sound/soc/qcom/qdsp6/` is untouched by the port** — only the
arm64 dts Makefile, `qcom_scm.c` and `st_accel_core.c` are modified. So the
running `7.3.0-rc3-dirty` kernel contains stock 7.3-rc3 audio code verbatim.

Patches produced (both compile clean, tree left pristine):

* `/root/port/patches/0001-q6apm-dai-start-stream-from-trigger.patch`
* `/root/port/patches/0002-q6apm-BOOK3GO-diagnostic-printks.patch` (applies on top of 0001)

---

## 1. The stated hypothesis for DEFECT 1 is WRONG — verified from source

`sound/soc/qcom/qdsp6/q6apm-dai.c`, `event_handler()` line **130**, lines
**149-153**:

```c
	case APM_CLIENT_EVENT_DATA_READ_DONE:
		snd_pcm_period_elapsed(substream);
		if (prtd->state == Q6APM_STREAM_RUNNING)
			q6apm_read(prtd->graph);
		break;
```

The re-queue **is** there, and `q6apm_read()` (`q6apm.c:509`) advances
`tx_data.dsp_buf` modulo `num_periods`, so the ring walk is correct. Nothing
is missing. The same shape is used by the older, well-proven `q6asm-dai.c`.

**Mainline has no fix for this, because there is nothing there to fix.** Upstream
history for the file (checked against github.com/torvalds/linux) ends at
"ASoC: qcom: qdsp6: Zero-initialize AudioReach module config" (18 Aug 2026),
which this tree already has; the whole Apr-2026 `q6dsp: few fixes` series
(incl. "q6apm-dai: reset queue ptr on trigger stop", visible in-tree as
`prtd->queue_ptr = 0` in `trigger(STOP)`) is already merged. There is **no
cherry-pick available** for either defect.

---

## 2. DEFECT 3 — resolved: there is no timing anomaly

`sound/core/pcm_lib.c:2027`, inside `wait_for_avail()`:

```c
		if (!tout) {
			pcm_dbg(substream->pcm, "%s timeout (DMA or IRQ trouble?)\n", ...);
			err = -EIO;
```

That and `pcm_native.c:2250` are the **only two** `-EIO` sites in the PCM core.
So `readi`/`writei` returning -EIO means "alsa-lib/ALSA poll timeout", never
"hardware error". The timeout is `max(10, buffer_size * 1100 / rate)` ms.

| ring | predicted timeout | observed wall clock |
|---|---|---|
| 24960 (6240x4) | 572 ms | 1.169 s total = 0.594 + 0.575 (two timeouts) |
| 130560 (16320x8) | 2992 ms | 6.08 s (two timeouts + setup) |

Because `q6apm_dai_pointer()` returns `ptr - 1`, the last read of a lap can
never be satisfied in full: the app waits out one timeout, gets a short count,
waits out a second, gets -EIO. **Two timeouts ~= 2x buffer duration at every
ring size** — that is the entire "2.2x slower than real time". Confidence:
**high, measured**. No pitch shift, no clock problem.

---

## 3. What I measured on the live machine (2026-09-23)

Capture `hw:0,2`, S16_LE 48 kHz stereo, routing set per `capture-path.md`.

**(a) The whole ring appears at once, before the stream is even started.**
`prepare()`, then poll `snd_pcm_avail()` (which forces a `HWSYNC` and hence the
driver `.pointer` callback) for 200 ms in PREPARED, then `start()`:

```
prepare rc=0 t=0.0052
  pre-start t=0.0053 .. 0.1905  avail=0 state=2   (PREPARED: HWSYNC is a no-op)
start rc=0 t=0.2141
t=0.2143 avail=24959 state=3
final  t=3.2791 avail=24959 state=3
```

`avail` is at the ring maximum **0.2 ms after start** and **never changes again
for 3 s**. The DSP read-completions had all arrived during the 214 ms the PCM
sat in PREPARED, i.e. within ~0.2 s of `prepare()`, not at 48 kHz.

**(b) It is a ring lap, not a byte count, and it tracks both factors.**

| period_size | periods | buffer | avail@0.3 s | avail@1.3 s |
|---|---|---|---|---|
| 6240 | 2 | 12480 | 12479 | 12479 |
| 6240 | 4 | 24960 | 24959 | 24959 |
| 6240 | 8 | 49920 | 49919 | 49919 |
| 1920 | 4 | 7680 | 7679 | 7679 |
| 12000 | 4 | 48000 | 47999 | 47999 |

Always exactly `buffer_size - 1`, always instantly, always frozen afterwards.
(Matches the other agent's five ring sizes.)

**(c) With no routing at all, `avail` stays 0** — so the completions do depend
on a backend being routed; the open itself is not enough.

**(d) Recovery**: `prepare()` on a RUNNING stream returns -EBUSY(-16) and then
`start()` returns -EBADFD(-77); only close/reopen recovers (confirmed by the
other agent).

---

## 4. What that means — two competing readings, and which one the evidence backs

Reading A (what the task assumed): *"the DSP streams and the ring is refilled
only once."*
Reading B: *"the graph never runs; the fragments queued in `prepare()` are
handed straight back, and nothing is behind them."*

The evidence favours **B**:

* 24959 frames = 0.52 s of audio delivered in ~1.4 ms (other agent's
  non-blocking run) and, in my run, complete before `snd_pcm_start()` was even
  called. No capture engine does that.
* The **playback** side of the same driver gets **zero** `DATA_WRITE_DONE`
  events ever, `hw_ptr` stuck at 0 (measured, `playback-path.md`). Capture and
  playback fail the same way; capture only *looks* different because
  `prepare()` has already handed fragments over that the DSP can flush back.
* Every sample is zero, in all 12 `TX SMIC MUX0` settings.

So: **the one-lap limit is a symptom of a DSP graph that never runs, not of a
missing re-queue.** I am marking this **medium-high confidence, inferred** —
the decisive bit (whether those read-dones carry `status != 0`, and whether
the re-queued reads are even sent) is *not observable from userspace*, which is
exactly what patch 0002 exists to answer.

### Under reading B, would the re-queue ever have run?

Yes, and that is a second, real defect regardless. Timeline: `q6apm_dai_prepare()`
sends `runtime->periods` read commands and only then, on the next line, stores
`prtd->state = Q6APM_STREAM_RUNNING`. The responses are dispatched from the GPR
**rx workqueue** (`drivers/soc/qcom/apr.c:185`, `create_singlethread_workqueue`,
so process context on another CPU). Responses to the first fragments can be
processed while the loop is still sending the later ones — and
`event_handler()` then takes the `state != RUNNING` branch and **silently drops
the re-queue**. That is a genuine lost-wakeup race in stock code. It is
**not** what is failing here (the responses arrived over ~200 ms, long after
the store), but it will bite the moment the DSP does start running.

---

## 5. The defects, by file and line (7.3-rc3 line numbers)

| # | where | what |
|---|---|---|
| D1 | `q6apm-dai.c:303-311` (`q6apm_dai_prepare`) | `prtd->state = Q6APM_STREAM_RUNNING` is stored **after** the `for (i = 0; i < runtime->periods; i++) q6apm_read()` loop, so a read-done processed on the GPR rx workqueue during the loop takes the `state != RUNNING` path in `event_handler()` (`q6apm-dai.c:151`) and never re-queues that fragment. Ring filled once, never refilled. |
| D1b | same loop | `q6apm_read()`'s return value is discarded. `gpr_send_port_pkt()` is `rpmsg_trysend()` (`apr.c:136`) — a **non-blocking** send that can fail — so a failed queue is completely silent. |
| D2 | `q6apm-dai.c:338` (`q6apm_dai_trigger`), `case SNDRV_PCM_TRIGGER_START:` at **345-347** | literally `break;`. All the work — `q6apm_graph_prepare()`, `q6apm_graph_start()`, fragment queueing, `state = RUNNING` — is in `q6apm_dai_prepare()` (`:214`). The DSP streams while the PCM is still PREPARED, where `snd_pcm_update_hw_ptr0()` discards every `snd_pcm_period_elapsed()`. Every standard ALSA app (which relies on `start_threshold` auto-start inside the first `read()`/`write()`) fails. |
| D3 | `q6apm.c:625-635`, `:597-604` | `graph_callback()` copies `rd_done->status` / `done->status` into `graph->result` and then reports the buffer as a good period **without ever checking it**. An errored/flushed fragment is indistinguishable from real audio. It also drops unknown `GPR_BASIC_RSP_RESULT` opcodes (`:654 default: break;`) and unknown opcodes (`:658 default: break;`) with **no log at all** — which is why "kernel log completely silent" has been the signature of every failure in this port. |

---

## 6. PATCH 0001 — start the stream from `trigger()`

Fixes D2 and D1/D1b. Full text:
`/root/port/patches/0001-q6apm-dai-start-stream-from-trigger.patch`

```diff
--- a/sound/soc/qcom/qdsp6/q6apm-dai.c
+++ b/sound/soc/qcom/qdsp6/q6apm-dai.c
@@ enum stream_state {
 	Q6APM_STREAM_IDLE = 0,
 	Q6APM_STREAM_STOPPED,
 	Q6APM_STREAM_RUNNING,
+	Q6APM_STREAM_PREPARED,
 };
@@ q6apm_dai_prepare()   /* after q6apm_graph_prepare() */
+	prtd->state = Q6APM_STREAM_PREPARED;
+
+	return 0;
+}
+
+static int q6apm_dai_start_stream(struct snd_soc_component *component,
+				  struct snd_pcm_substream *substream)
+{
+	...
+	if (prtd->state == Q6APM_STREAM_RUNNING)
+		return 0;
+	prtd->state = Q6APM_STREAM_RUNNING;	/* BEFORE the first q6apm_read() */
 	ret = q6apm_graph_start(prtd->graph);
 	if (ret) {
 		dev_err(dev, "Failed to Start Graph %d\n", ret);
+		prtd->state = Q6APM_STREAM_STOPPED;
 		return ret;
 	}
+	if (!q6apm_is_graph_in_push_pull_mode(prtd->graph) &&
+	    substream->stream == SNDRV_PCM_STREAM_CAPTURE) {
+		for (i = 0; i < runtime->periods; i++) {
+			ret = q6apm_read(prtd->graph);
+			if (ret < 0) {
+				dev_err(dev, "Error queuing capture buffer %d\n", ret);
+				q6apm_graph_stop(prtd->graph);
+				prtd->state = Q6APM_STREAM_STOPPED;
+				return ret;
+			}
+		}
+	}
+	return 0;
 }
@@ q6apm_dai_trigger()
 	case SNDRV_PCM_TRIGGER_START:
 	case SNDRV_PCM_TRIGGER_RESUME:
 	case SNDRV_PCM_TRIGGER_PAUSE_RELEASE:
+		ret = q6apm_dai_start_stream(component, substream);
 		break;
```

Four changes, each for a stated reason:

1. **`q6apm_graph_start()` + capture fragment queueing move to `trigger(START)`.**
   That is the conventional place, and it is where mainline moved the *backend*
   in "ASoC: qcom: q6apm-lpass-dai: move graph start to trigger" (Apr 2026), so
   the direction of travel upstream is the same.
2. **`prtd->state = Q6APM_STREAM_RUNNING` is stored before the first
   `q6apm_read()`**, closing the lost-re-queue race.
3. **`q6apm_read()`'s return is checked**, with rollback, so a silent
   `rpmsg_trysend()` failure becomes a visible error instead of a dead stream.
4. **New `Q6APM_STREAM_PREPARED` state.** Needed so that `q6apm_dai_prepare()`'s
   own re-entry guard (`if (prtd->state) { q6apm_graph_stop(); q6apm_free_fragments(); }`)
   still fires when `prepare()` is called twice without an intervening start —
   which it previously did because `prepare()` set RUNNING. **This is the
   "prepare may be called more than once" case, handled.** `q6apm_dai_start_stream()`
   is additionally idempotent (`if (state == RUNNING) return 0;`) so a
   trigger(START) on an already-running stream is a no-op.

### Is sleeping in `trigger()` legal here? — verified, yes

`q6apm_graph_start()` is synchronous (it waits on `graph->cmd_wait`) and
`q6apm_read()` does `mutex_lock()` + `GFP_KERNEL` allocation, so `trigger()`
must be non-atomic. `sound/soc/qcom/qdsp6/topology.c:1197`,
`audioreach_link_load()`, sets **`link->nonatomic = true`** on every DAI link
this driver ever gets, and `soc-pcm.c:3054` propagates it to `pcm->nonatomic`.
So the PCM stream lock is a mutex, not a spinlock, and sleeping in `trigger()`
and in `.ack` is legal. (This also **kills candidate (d)** from
`playback-path.md`: `q6apm_dai_ack()` is *not* running in atomic context.)

### Risks, honestly

* **Ordering change (main risk).** Today the FE graph is started at FE
  `prepare()`, i.e. *before* the DPCM backends are prepared/started. After the
  patch it starts at FE `trigger(START)`, i.e. *after* the BE trigger. That is
  the correct order and the one upstream is moving to, but it is a real
  behavioural change and could regress a platform that depends on the DSP graph
  being live early (DisplayPort is called out in the upstream cover letter as
  sensitive to graph-start timing). Untestable here without flashing.
* **`RESUME` / `PAUSE_RELEASE` now call `q6apm_graph_start()`.** Neither is
  advertised in `q6apm_dai_hardware_*` today, so this should be dead code, but
  if PAUSE is ever added, a full graph restart is the wrong semantics.
* **The narrower alternative** — leave `prepare()` alone and only move
  `prtd->state = RUNNING` above the queue loop — fixes D1 and nothing else;
  `arecord` would still fail with -EIO. I judged that not worth shipping alone,
  but it is the zero-risk subset if the ordering change frightens you.
* **This patch will not, on its own, make the microphone work** if reading B is
  right. Expect it to change the symptom from "one fake lap then -EIO" to
  "nothing at all, cleanly" — which is progress, because it stops the driver
  from manufacturing 0.52 s of fake audio.

### Compile proof

```
# cd /root/kernel && patch -p1 < .../0001-...patch
patching file sound/soc/qcom/qdsp6/q6apm-dai.c
# make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- sound/soc/qcom/qdsp6/q6apm-dai.o
  CC [M]  sound/soc/qcom/qdsp6/q6apm-dai.o
```

Zero warnings, zero errors. The kernel tree was then restored with
`git checkout -- sound/soc/qcom/qdsp6/` and `git status` is clean again —
**nothing was rebuilt or flashed.**

---

## 7. PATCH 0002 — the diagnostic printks (one boot settles everything)

`/root/port/patches/0002-q6apm-BOOK3GO-diagnostic-printks.patch`, applies on
top of 0001, builds clean (`CC [M] q6apm-dai.o`, `CC [M] q6apm.o`).

All lines are tagged `BOOK3GO:` so `dmesg | grep BOOK3GO` is the whole report.

In `q6apm.c`, `graph_callback()`:

* every **RD done**: token, `status`, `data_size`, `num_frames`, `flags`
  (field names verified against `audioreach.h:378` — the struct has
  `data_size`/`num_frames`, *not* `buf_size`);
* every **WR done with non-zero status**;
* the two previously silent `default:` arms — unknown `GPR_BASIC_RSP_RESULT`
  opcode+status, and unknown GPR opcode+token.

In `q6apm-dai.c`:

* `q6apm_dai_ack()`: `appl_ptr`, `queue_ptr`, `period_size`, `avail_periods`,
  `state`, and each `q6apm_write_async()` return code;
* `event_handler(DATA_READ_DONE)`: whether the re-queue was taken and what
  `q6apm_read()` returned, or the state that suppressed it.

### Outcome map

| what dmesg shows | conclusion |
|---|---|
| `RD done ... status != 0` on the first fragments | reading **B**: the DSP is flushing the fragments back, the graph is not running. Stop patching q6apm-dai and go after the graph/clocks. |
| `RD done ... status 0 data_size 0 frames 0` | graph running but producing nothing — backend/codec-DMA side. |
| `rd requeue ... rc=0` with no further `RD done` | the DSP accepted the read command and never answered: DSP/graph state, not driver. |
| `rd requeue ... rc<0` | the `rpmsg_trysend()` path is failing; D1b is the live bug. |
| `rd done ... NO requeue, state=N` | the D1 race is live after all. |
| no `ack:` lines during playback | ALSA never calls `.ack`; playback must queue from `trigger(START)` the way capture does. |
| `ack:` + `write_async rc=0` + `basic rsp opcode 0x... status != 0` | the DSP is rejecting the write buffers; the status names the objection. |
| `ack:` + `rc=0` + total DSP silence | DSP accepts and never renders — chase `q6prm` `LPASS_CLK_ID_RX_CORE_MCLK` / `RX_CORE_NPL_MCLK` (enable_count 0 during playback vs TX at 2). |

**I did not write a "queue playback from prepare()" patch.** The source does not
make that obviously right: `.ack` *is* wired (`soc-pcm.c:3099` sets
`rtd->ops.ack` unconditionally when the component has `.ack`, and
`pcm_lib.c:2258` calls it on every appl_ptr update), and it is **not** atomic
(nonatomic link, above), so the two cheapest explanations for "playback queues
nothing" are already excluded on paper. Guessing between the remaining three
without the printk would be exactly the kind of confident causal story that has
been wrong twice today.

---

## 8. Confidence ledger

| claim | status |
|---|---|
| The `q6apm_read()` re-queue exists in this tree and this kernel | **verified** (source + clean `git status`) |
| Mainline has no fix to cherry-pick for either defect | **verified** (upstream commit list to Aug 2026) |
| -EIO is the alsa-lib/ALSA wait timeout; DEFECT 3 is an artifact | **verified** (only two -EIO sites; timeout formula matches at 2 ring sizes) |
| Capture stops at exactly `buffer_size - 1` and never advances again | **verified**, 5+ ring geometries |
| The full lap is delivered before `snd_pcm_start()` is called | **verified** (my avail-poll run) |
| `trigger(START)` is a no-op and all start work is in `prepare()` | **verified** (source) |
| `trigger()`/`ack` may sleep on this driver | **verified** (`topology.c:1197`) |
| The `state`-set-after-queue-loop race can drop re-queues | **verified by inspection**; not proven to be what fires here |
| The DSP graph never actually runs (reading B) | **inferred**, medium-high. Falsified by patch 0002 showing `RD done status 0` with plausible `data_size`/`num_frames`. |
| Patch 0001 alone will make the mic work | **not claimed.** I expect it will not. |
