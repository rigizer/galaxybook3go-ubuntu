# Galaxy Book3 Go (SC7280) — playback path notes

Card 0 `SC7280-GalaxyBook3Go`. Playback PCMs `hw:0,0` (MultiMedia1), `hw:0,1`
(MultiMedia2). Topology backends: `device104 DISPLAY_PORT_RX`,
`device113 RX_CODEC_DMA_RX_0`, `device120 TX_CODEC_DMA_TX_3`.

Hypothesis under test: playback fails for the same reason capture did —
`aplay` lets the implicit auto-start (start_threshold) start the stream and
that path returns -EIO, while an explicit `snd_pcm_prepare()` +
`snd_pcm_start()` works.

## Mixer control names (actual, from `amixer -c0 controls`)

Note the DPCM routing controls are named `<BE> Audio Mixer <FE>`, NOT
`MultiMedia1 Mixer <BE>` as on capture side (capture uses
`MultiMedia3 Mixer TX_CODEC_DMA_TX_3`).

```
numid=130 'DISPLAY_PORT_RX_0 Audio Mixer MultiMedia1'
numid=129 'DISPLAY_PORT_RX_0 Audio Mixer MultiMedia2'
numid=132 'RX_CODEC_DMA_RX_0 Audio Mixer MultiMedia1'
numid=131 'RX_CODEC_DMA_RX_0 Audio Mixer MultiMedia2'
numid=126 'stream0.vol_ctrl0 MultiMedia1 Playback Volume'
numid=127 'stream1.vol_ctrl1 MultiMedia2 Playback Volume'
```

## 2026-09-23 — CONFIRMED: playback has the SAME defect, and explicit start fixes it

### Baseline (auto-start, aplay) fails exactly like arecord did

```
amixer -c0 cset name='RX_CODEC_DMA_RX_0 Audio Mixer MultiMedia1' 1
aplay -D hw:0,0 -f S16_LE -r 48000 -c 2 -d 3 /dev/zero
  -> aplay: pcm_write:2191: write error: Input/output error
```
Fails after 0.72 s wall, kernel log completely silent (`dmesg -C` before, nothing
after). Same signature as the capture bug.

### Explicit start WORKS

`/tmp/play.py` (ctypes on libasound.so.2, source at the bottom). It sets
`start_threshold` to a huge value so alsa-lib never auto-starts, prefills the
whole ring with `snd_pcm_writei()`, then calls `snd_pcm_start()` explicitly.

```
open 0
hw_params 0
actual period_size=16320 buffer_size=130560 periods=8
default start_threshold 1
sw_params 0
prepare 0
state after prepare 2          (PREPARED)
explicit start rc=0 state=3 t=0.002   (RUNNING)
writei err -5 Input/output error at frames=130560 t=3.212 state=3
TOTAL frames=130560 elapsed=3.212 state=3
```

So `snd_pcm_writei()` accepts data and the stream runs. Note `default
start_threshold 1` — that is why aplay/auto-start dies: the very first
`writei` trips the threshold and takes the in-write auto-start path, the same
path that returns -EIO on capture.

### And playback hits the SAME one-lap limit

130560 frames = exactly `buffer_size`, then -EIO. With `PER=6240 NPER=4`
(buffer 24960) it stops at exactly 24960. Scales with the ring.

### *** CORRECTION — the above "works" is an ILLUSION. Playback never runs. ***

Instrumented run (`/tmp/play3.py`, monitor thread calling
`snd_pcm_avail_update()` every 100 ms while the writer blocks):

```
period=6240 buffer=24960
prefill done tot=24960 avail=0
start 0
  t=0.002 state=3 avail=0
  t=0.103 state=3 avail=0
  t=0.203 state=3 avail=0
  t=0.304 state=3 avail=0
  t=0.404 state=3 avail=0
  t=0.505 state=3 avail=0
writei err -5 Input/output error tot=24960 t=0.594
```

**`avail` is 0 for the entire life of the stream.** The hardware pointer never
moves. So the `buffer_size` frames "accepted" are just the prefill filling an
empty ring that is never drained; nothing is consumed by the DSP.

The -EIO is `wait_for_avail()`'s timeout in `sound/core/pcm_lib.c`
("write error (DMA or IRQ trouble?)"), whose timeout is
`buffer_size * 1100 / rate` ms:

| buffer_size | predicted timeout | observed -EIO |
|---|---|---|
| 24960  | 572 ms  | 594 ms  |
| 130560 | 2992 ms | 3212 ms (incl. prefill) |

Exact match. So playback is **not** the capture bug. It is:
**the DSP never returns a single `APM_CLIENT_EVENT_DATA_WRITE_DONE`.**
`q6apm_dai_pointer()` returns `q6apm_get_hw_pointer() * period_size` and
`graph_callback()` only sets `hw_ptr = token + 1` on a write-done, so hw_ptr
stays 0 forever.

The apparent "roughly real-time" throughput of the drop/prepare/refill recovery
loop below is the same coincidence: each lap simply costs one
`buffer_size * 1.1` timeout, which is ~= one buffer duration. It is not audio.

### Recovery loop (works mechanically, but pumps nothing)

`snd_pcm_prepare()` from RUNNING returns -EBUSY(-16). `snd_pcm_drop()` first,
then `prepare()`, refill, `snd_pcm_start()` — that does resume accepting
writes indefinitely. Useful to know for the capture side; useless for playback
until write-done events actually arrive.

### Conclusion

Playback's problem is NOT the implicit-start bug. The playback graph never
consumes a single buffer.

## Kernel-side evidence

`/proc/asound/card0/pcm0p/sub0/status` sampled 1.5 s into a live stream
(PER=16320 NPER=8):

```
state: RUNNING
delay       : 130560
avail       : 0
avail_max   : 114240
hw_ptr      : 0
appl_ptr    : 130560
```

`hw_ptr` is 0 with the whole ring handed to the driver.

### The RX backend DOES come up — routing is not the problem

`/sys/kernel/debug/clk/clk_summary` sampled during the same live stream:

```
 lpass-rx-mclk   1  1  0  9600000  ... Y  3210000.soundwire  iface
```

At idle that clock is `0 0 ... N`. So DAPM powers the RX SoundWire master
(`3210000.soundwire`) when the stream runs — the BE really is being prepared
and enabled. Both WCD938x SoundWire devices are enumerated:

```
sdw:2:0:0217:010d:00:4  (master-2, 3210000.soundwire = RX)
sdw:3:0:0217:010d:00:3  (master-3, 3230000.soundwire = TX)
```

Setting the full RX codec chain changes **nothing** (same -EIO, same hw_ptr 0):

```sh
amixer -c0 cset name='RX_CODEC_DMA_RX_0 Audio Mixer MultiMedia1' 1
amixer -c0 cset name='RX_MACRO RX0 MUX' AIF1_PB
amixer -c0 cset name='RX_MACRO RX1 MUX' AIF1_PB
amixer -c0 cset name='RX INT0_1 MIX1 INP0' RX0
amixer -c0 cset name='RX INT1_1 MIX1 INP0' RX1
amixer -c0 cset name='RX INT0_1 INTERP' 'RX INT0_1 MIX1'
amixer -c0 cset name='RX INT1_1 INTERP' 'RX INT1_1 MIX1'
amixer -c0 cset name='HPHL_RDAC Switch' 1
amixer -c0 cset name='HPHR_RDAC Switch' 1
amixer -c0 cset name='HPHL Switch' 1
amixer -c0 cset name='HPHR Switch' 1
amixer -c0 cset name='RX_COMP1 Switch' 1
amixer -c0 cset name='RX_COMP2 Switch' 1
amixer -c0 cset name='LDOH Enable Switch' 1
amixer -c0 cset name='CLSH Switch' 1
amixer -c0 cset name='RX_RX0 Digital Volume' 84
amixer -c0 cset name='RX_RX1 Digital Volume' 84
amixer -c0 cset name='HPHL Volume' 20
amixer -c0 cset name='HPHR Volume' 20
```

MultiMedia2 (`hw:0,1`) behaves identically. So it is generic to playback, not
to one FE and not to codec routing.

### Two other facts worth keeping

- With **no** backend routed, `snd_pcm_open("hw:0,0")` returns **-EINVAL(-22)**
  outright. So a successful open already proves a BE was bound. (It also means
  the earlier "open failed" runs were a mixer mistake, not a driver state.)
- **DisplayPort playback is not testable.** With only
  `DISPLAY_PORT_RX_0 Audio Mixer MultiMedia1 = 1`, `snd_pcm_open("hw:0,0")`
  returns -EINVAL. Nothing is connected, so the DP BE has no valid link.
  It cannot be used as a control experiment today.
- Careless shell trap that cost a run: `amixer ... cset name=X 1>/dev/null`
  parses as an fd-1 redirect, so the value is never set. Use
  `amixer ... cset name=X 1 >/dev/null`. These controls also report
  `values=2` (`on,off`); only index 0 is settable, and the working capture
  control `MultiMedia3 Mixer TX_CODEC_DMA_TX_3` reads `on,off` too, so that
  is normal and not a defect.

## Where the bug must be — code analysis

Installed topology `/lib/firmware/qcom/qcs6490/SC7280-GalaxyBook3Go-tplg.bin`
(18212 bytes) contains:

| module | id | count |
|---|---|---|
| WR_SHARED_MEM_EP | 0x07001000 | 2 |
| RD_SHARED_MEM_EP | 0x07001001 | 1 |
| SH_MEM_PULL_MODE | 0x07001006 | **0** |
| SH_MEM_PUSH_MODE | 0x07001007 | **0** |

No pull/push modules, so `q6apm_graph_open()` leaves
`graph->info->is_push_pull_mode = false` and both directions use the
fragment/`SHARED_MEM_EP` path.

That is the asymmetry that explains everything:

- **Capture** queues its buffers in `q6apm_dai_prepare()`
  (`for (i = 0; i < runtime->periods; i++) q6apm_read(prtd->graph);`) — a path
  that demonstrably works on this box.
- **Playback** queues nothing in `prepare()`. Every buffer is submitted from
  **`q6apm_dai_ack()`**:

```c
avail_periods = (runtime->control->appl_ptr - prtd->queue_ptr)/runtime->period_size;
for (i = 0; i < avail_periods; i++) {
        ret = q6apm_write_async(prtd->graph, prtd->pcm_count, 0, 0, NO_TIMESTAMP);
        ...
        prtd->queue_ptr += runtime->period_size;
}
```

`hw_ptr` for playback is only ever set by `graph_callback()`'s
`DATA_CMD_RSP_WR_SH_MEM_EP_DATA_BUFFER_DONE_V2` case
(`atomic_set(&graph->rx_data.hw_ptr, token + 1)`). Zero forever means zero
write-done responses.

Three candidate causes remain, and they are **indistinguishable from
userspace** because all three are silent:

1. `q6apm_dai_ack()` is never invoked, so `q6apm_write_async()` is never
   called. (`rtd->ops.ack = snd_soc_pcm_component_ack` is wired
   unconditionally in `soc_new_pcm()` for DPCM FEs in this tree, so this would
   have to be an ALSA-core gating condition.)
2. `q6apm_write_async()` is called and `gpr_send_port_pkt()` succeeds, but the
   DSP rejects the buffer. A rejection arrives as `GPR_BASIC_RSP_RESULT` with
   `result->opcode == DATA_CMD_WR_SH_MEM_EP_DATA_BUFFER_V2`, which
   `graph_callback()` drops on the floor (`default: break;`) with **no log**.
3. The DSP accepts the buffers but never renders them because the RX codec-DMA
   endpoint has no clock on the DSP side (q6prm), so no write-done is produced.

Note also `q6apm_write_async()` takes `mutex_lock(&graph->lock)` and calls
`gpr_send_port_pkt()`, while `.ack` runs under the PCM stream spinlock. This
kernel has `CONFIG_PREEMPT=y` but `CONFIG_DEBUG_ATOMIC_SLEEP` is **not** set,
so a sleep-in-atomic there would be completely silent. That is a fourth thing
the debug patch below would expose.

## MOST SPECIFIC NEXT STEP

A three-line printk patch settles it in one boot. In
`sound/soc/qcom/qdsp6/q6apm-dai.c`:

```c
/* in q6apm_dai_ack(), playback branch */
dev_info(component->dev, "ack: appl=%lu queue=%lu avail_periods=%d\n",
         (unsigned long)runtime->control->appl_ptr,
         (unsigned long)prtd->queue_ptr, avail_periods);
/* and after each q6apm_write_async() */
dev_info(component->dev, "write_async rc=%d\n", ret);
```

and in `sound/soc/qcom/qdsp6/q6apm.c`, `graph_callback()`:

```c
default:
        dev_info(dev, "unhandled GPR opcode 0x%08x token 0x%08x\n",
                 hdr->opcode, hdr->token);
        break;
/* and in the GPR_BASIC_RSP_RESULT switch */
default:
        dev_info(dev, "basic rsp opcode 0x%08x status %d\n",
                 result->opcode, result->status);
        break;
```

Outcome map:
- no `ack:` lines at all → cause 1 (ALSA/DPCM never calls `.ack`); fix is to
  queue playback buffers from `q6apm_dai_prepare()`/`trigger(START)` the way
  capture does, instead of relying on `.ack`.
- `ack:` lines with `write_async rc=0` plus `basic rsp opcode 0x...
  status != 0` → cause 2; the status value names the DSP's objection
  (usually a media-format or buffer-size mismatch on WR_SHARED_MEM_EP).
- `ack:` lines, `rc=0`, and total silence from the DSP → cause 3; look next at
  `q6prm` `LPASS_CLK_ID_RX_CORE_MCLK` / `RX_CORE_NPL_MCLK`, which stay at
  enable_count **0** during playback while `TX_CORE_MCLK`/`TX_CORE_NPL_MCLK`
  sit at 2 from the working capture path. That asymmetry is real and is the
  best single clue if cause 3 holds.

Do NOT chase DAPM debugfs (all widgets read `Off` on this card) and do not
chase the RX mixer chain further — both are ruled out above.

## Tools left on the target

- `/tmp/play.py`   — env: `DEV PER NPER SECS EXP PREFILL`; explicit-start harness
- `/tmp/play2.py`  — recovery loop (`drop`+`prepare`+refill+`start` on -EIO)
- `/tmp/play3.py`  — explicit-start harness with a 100 ms `snd_pcm_avail_update()`
                     monitor thread; this is the one that proves hw_ptr is stuck

## Side finding useful for the CAPTURE bug

`snd_pcm_prepare()` on a RUNNING stream returns **-EBUSY(-16)**. Call
`snd_pcm_drop()` first. `drop` + `prepare` + refill + `snd_pcm_start()`
resumes a stream after the one-lap -EIO indefinitely, so the capture side can
be made continuous in userspace (with a gap per lap) with that recipe.

