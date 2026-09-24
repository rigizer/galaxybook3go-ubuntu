# Galaxy Book3 Go (SC7280) — capture path notes

Card 0 `SC7280-GalaxyBook3Go`, capture PCM `hw:0,2` (`MultiMedia3 Capture`).
Backend must be `TX_CODEC_DMA_TX_3` (topology declares no VA_CODEC_DMA_TX_0).

## 2026-09-23 — WORKING: real buffers obtained

Mixer sequence (only two controls, from power-on defaults, no reboot):

```sh
amixer -c 0 cset name='MultiMedia3 Mixer TX_CODEC_DMA_TX_3' 1
amixer -c 0 cset name='TX SMIC MUX0' ADC0     # 0-based tx-macro enum -> WCD ADC1
```

Then capture MUST be stereo (`-c 2`); mono gives "Channels count non available".

### The missing piece: do NOT let the first read() auto-start the stream

`arecord -D hw:0,2 -f S16_LE -r 48000 -c 2 -d 3 x.wav` fails with
`arecord: pcm_read:2285: read error: Input/output error` (44-byte file, kernel
log completely silent) **with the exact same mixer state that works**.

What works is an explicit `snd_pcm_prepare()`, a pause, then an explicit
`snd_pcm_start()` before the first `snd_pcm_readi()`. With that, the same mixer
state returns full periods:

```
prepare        rc=0
(sleep)
start          rc=0
state after start: 3 (RUNNING)
readi 0 rc=6240
readi 1 rc=6240
readi 2 rc=6240
```

6240 frames = one full period, 24960 bytes each. Samples all zero (expected:
path is the headset mic, nothing plugged in).

Replayable test program (on the target, no dev packages needed):
`/tmp/cap.py` — python3 + ctypes on `libasound.so.2`. Source kept below.

### Reproduce

```sh
amixer -c 0 cset name='MultiMedia3 Mixer TX_CODEC_DMA_TX_3' 1
amixer -c 0 cset name='TX SMIC MUX0' ADC0
SLEEP=12 python3 /tmp/cap.py
```

### Why auto-start fails — the mechanism

`q6apm_dai_prepare()` (sound/soc/qcom/qdsp6/q6apm-dai.c) does **everything**:
`q6apm_graph_prepare()`, `q6apm_graph_start()`, and then, for capture, queues
`runtime->periods` `q6apm_read()` buffers, and sets
`prtd->state = Q6APM_STREAM_RUNNING`. `q6apm_dai_trigger(START)` is a **no-op**
(`case SNDRV_PCM_TRIGGER_START: break;`).

So the DSP is already streaming the moment `prepare` returns, and it calls
`snd_pcm_period_elapsed()` from `event_handler(APM_CLIENT_EVENT_DATA_READ_DONE)`.
While the PCM state is still `PREPARED`, `snd_pcm_update_hw_ptr0()` drops those
events on the floor. The stream only starts accumulating once the PCM state is
`RUNNING` — which an explicit `snd_pcm_start()` does immediately after prepare,
but which `arecord`'s in-read auto-start does not achieve in time / correctly.

`arecord` fails after ~0.62 s, not after a 10 s wait, so it is not the
`wait_for_avail` timeout.

Bisection results (script `/tmp/cap2.py` on target):

| explicit snd_pcm_start | sw_params set | start_threshold | result |
|---|---|---|---|
| yes | no  | default | readi 6240, 6240 — OK |
| no  | no  | default | readi -5 EIO |
| no  | yes | 1       | readi -5 EIO |
| yes | yes | 6240    | readi 6240, 6240 — OK |

Sleeping between prepare and start makes no difference (SLEEP=0 works too).

Also tried and rejected:
- `arecord -M` (mmap): opens, state goes RUNNING, but `hw_ptr` never advances
  — hangs forever. Had to `pkill -9 arecord`.
- `arecord -D plughw:0,2` with identical format: plug is a pass-through here,
  same EIO.

### Remaining defect: stream stops after a fixed amount

With explicit start, a long capture reproducibly yields exactly **130559
frames** (522236 bytes) and then `readi` returns `-EIO`, regardless of how
long you ask for, and regardless of codec routing (adding `TX_AIF1_CAP Mixer
DEC0/DEC1`, `TX SMIC MUX1 ADC1`, `ADC1/ADC2 Switch` changes nothing). Wall
time for that is ~6.1 s for 2.72 s of audio, i.e. the data arrives at roughly
**half real time** (~24 kHz effective on a 48 kHz stream). Worth investigating
as a separate bug.

Reading `q6apm_dai_pointer()` explains the odd "-1":

```c
ptr = q6apm_get_hw_pointer(prtd->graph, substream->stream) * runtime->period_size;
if (ptr)
        return ptr - 1;
```

and `graph_callback()` sets `hw_ptr = token + 1`, cycling 1..periods. So
130559 = (periods * period_size) - 1 = **exactly one full ring buffer**. The
default hw_params this script negotiates give period_bytes 65280 / 8 periods
= 130560 frames = 2.72 s, which is exactly what came out. The ~6.1 s of wall
time is most likely 2.72 s of real-time delivery followed by a long blocking
wait that ends in `-EIO`, i.e. **the sample rate is fine and the real defect
is that the DSP ring stops being refilled after exactly one lap**. (The rival
"half-rate / SoundWire sinterval" reading is less likely, because the explicit
`snd_pcm_start()` happens microseconds after `prepare`, leaving no room for a
whole 2.72 s generation to be filled and discarded.)

Next thing to test (NOT yet run — the tooling went down before it could be):
request `periods = 4, period_size = 6240` (arecord's defaults) with the
explicit-start script. If the capture then stops at **24959** frames, "stops
after exactly one buffer lap" is confirmed and the bug is in the `q6apm_read()`
re-queue from `event_handler(APM_CLIENT_EVENT_DATA_READ_DONE)`, not in routing
or clocking. If it instead stops at 130559 again, the limit is a fixed byte
count and the ring size is irrelevant.

A ready-made script for that test is in the "Next experiment" section below.

**2026-09-23 — that test has now been RUN and the ring-lap theory is CONFIRMED.**

```
$ timeout 30 python3 /tmp/cap4.py 6240 4 2 1
start 0
readi err -5 Input/output error at frames=24959 t=1.168 state=3
TOTAL frames=24959 elapsed=1.168 nonzero=0
```

24959 = `buffer_size - 1` for a 4 x 6240 ring, vs 130559 for the 8 x 16320
ring. So the limit scales with the ring, it is not a fixed byte count, and the
bug is the `q6apm_read()` re-queue from
`event_handler(APM_CLIENT_EVENT_DATA_READ_DONE)` — not routing, not clocking.

Also newly established (from the playback investigation):
`snd_pcm_prepare()` on a RUNNING stream returns **-EBUSY(-16)**, so recovery
after the -EIO needs `snd_pcm_drop()` **first**, then `prepare()`, then
`snd_pcm_start()`. That sequence does resume delivery indefinitely, lap after
lap, so continuous capture is achievable in userspace today at the cost of a
gap per lap.

### Next experiment (ready to paste)

```sh
cat > /tmp/cap4.py <<'EOF'
import ctypes,time,sys
PER=int(sys.argv[1]); NPER=int(sys.argv[2]); SECS=float(sys.argv[3]); EXP=int(sys.argv[4])
a=ctypes.CDLL("libasound.so.2"); a.snd_strerror.restype=ctypes.c_char_p
h=ctypes.c_void_p(); assert a.snd_pcm_open(ctypes.byref(h),b"hw:0,2",1,0)==0
hp=ctypes.c_void_p(); a.snd_pcm_hw_params_malloc(ctypes.byref(hp))
a.snd_pcm_hw_params_any(h,hp); a.snd_pcm_hw_params_set_access(h,hp,3)
a.snd_pcm_hw_params_set_format(h,hp,2); a.snd_pcm_hw_params_set_channels(h,hp,2)
r=ctypes.c_uint(48000); dd=ctypes.c_int(0)
a.snd_pcm_hw_params_set_rate_near(h,hp,ctypes.byref(r),ctypes.byref(dd))
if PER:
    ps=ctypes.c_ulong(PER)
    print("set_period",a.snd_pcm_hw_params_set_period_size_near(h,hp,ctypes.byref(ps),ctypes.byref(dd)),"->",ps.value)
    np=ctypes.c_uint(NPER)
    print("set_periods",a.snd_pcm_hw_params_set_periods_near(h,hp,ctypes.byref(np),ctypes.byref(dd)),"->",np.value)
print("hw_params",a.snd_pcm_hw_params(h,hp))
ps=ctypes.c_ulong(0); a.snd_pcm_hw_params_get_period_size(hp,ctypes.byref(ps),ctypes.byref(dd))
bs=ctypes.c_ulong(0); a.snd_pcm_hw_params_get_buffer_size(hp,ctypes.byref(bs))
print("actual period_size=%d buffer_size=%d"%(ps.value,bs.value))
print("prepare",a.snd_pcm_prepare(h))
if EXP: print("start",a.snd_pcm_start(h))
buf=ctypes.create_string_buffer(int(ps.value)*4)
t0=time.time(); got=0; nz=0
while got < 48000*SECS:
    n=a.snd_pcm_readi(h,buf,ps.value)
    if n<0:
        print("readi err %d %s at frames=%d t=%.3f state=%d"%(n,a.snd_strerror(n).decode(),got,time.time()-t0,a.snd_pcm_state(h))); break
    got+=n; nz+=sum(1 for b in buf.raw[:n*4] if b)
print("TOTAL frames=%d elapsed=%.3f nonzero=%d"%(got,time.time()-t0,nz))
a.snd_pcm_close(h)
EOF
timeout 60 python3 /tmp/cap4.py 6240  4 10 1   # arecord-sized ring, explicit start
timeout 60 python3 /tmp/cap4.py 16320 8 10 1   # big ring, explicit start
timeout 60 python3 /tmp/cap4.py 6240  4 10 0   # arecord-sized ring, auto-start
```

Also worth trying: on `-EIO`/`-EPIPE`, call `snd_pcm_prepare()` + `snd_pcm_start()`
and keep reading. If that resumes delivery, continuous capture is achievable
in userspace today (at the cost of a gap per lap) while the kernel re-queue
bug is fixed properly.

### DAPM observation

All 455 DAPM widget files under
`/sys/kernel/debug/asoc/SC7280-GalaxyBook3Go/*/dapm/` read `Off` — at
power-on defaults, after a failed `arecord`, while the PCM is open +
hw_params'd + PREPARED, **and** ~2 s into a stream that was successfully
delivering periods. So the DAPM graph never reports a single powered widget on
this card, which means **DAPM debugfs is useless as an instrument here** and
the earlier plan of "walk the graph back from MultiMedia3 Capture and find the
first widget that will not power up" cannot work. Do not spend more time on it.

Note also that in that same run, reading the debugfs tree concurrently with a
running capture appeared to disturb it (`/proc/asound/card0/pcm2c/sub0/status`
read `closed` and the capture returned 65279 frames instead of the usual
130559) — the dump walks the DAPM mutex. Don't dump while capturing.

### /tmp/cap.py

```python
import ctypes, sys, time, os
a=ctypes.CDLL("libasound.so.2")
a.snd_strerror.restype=ctypes.c_char_p
def chk(r,what):
    print("%-22s rc=%d %s"%(what,r,a.snd_strerror(r).decode() if r<0 else ""),flush=True)
    return r
h=ctypes.c_void_p()
SND_PCM_STREAM_CAPTURE=1
r=a.snd_pcm_open(ctypes.byref(h),b"hw:0,2",SND_PCM_STREAM_CAPTURE,0); chk(r,"open")
if r<0: sys.exit(1)
SND_PCM_ACCESS_RW_INTERLEAVED=3
SND_PCM_FORMAT_S16_LE=2
hp=ctypes.c_void_p()
a.snd_pcm_hw_params_malloc(ctypes.byref(hp))
chk(a.snd_pcm_hw_params_any(h,hp),"hw_params_any")
chk(a.snd_pcm_hw_params_set_access(h,hp,SND_PCM_ACCESS_RW_INTERLEAVED),"set_access")
chk(a.snd_pcm_hw_params_set_format(h,hp,SND_PCM_FORMAT_S16_LE),"set_format")
chk(a.snd_pcm_hw_params_set_channels(h,hp,2),"set_channels")
rate=ctypes.c_uint(48000); d=ctypes.c_int(0)
chk(a.snd_pcm_hw_params_set_rate_near(h,hp,ctypes.byref(rate),ctypes.byref(d)),"set_rate")
chk(a.snd_pcm_hw_params(h,hp),"hw_params")
chk(a.snd_pcm_prepare(h),"prepare")
print("PREPARED, sleeping",os.environ.get("SLEEP","6"),flush=True)
time.sleep(float(os.environ.get("SLEEP","6")))
chk(a.snd_pcm_start(h),"start")
time.sleep(0.5)
print("state after start:",a.snd_pcm_state(h),flush=True)
buf=ctypes.create_string_buffer(6240*4)
for i in range(3):
    r=a.snd_pcm_readi(h,buf,6240)
    print("readi",i,"rc=",r, a.snd_strerror(r).decode() if r<0 else "",flush=True)
    if r>0:
        nz=sum(1 for b in buf.raw[:r*4] if b!=0)
        print("  nonzero bytes:",nz,"/",r*4,flush=True)
    else: break
a.snd_pcm_close(h)
```

## Instrumentation notes (this kernel)

- `CONFIG_KPROBES` is not set, there is no `/sys/kernel/debug/tracing` (no
  ftrace), and `CONFIG_DYNAMIC_DEBUG` is absent. DAPM debugfs is the only
  instrument.
- `/sys/kernel/debug/asoc/` requires root to traverse.

## Hazards (do not repeat)

- Never `i2cdetect` / raw i2c on i2c-10 — panics the machine.
- Never unbind/rebind ADSP / q6 / audio drivers — `clk_q6dsp_prepare` NULL-derefs
  while holding the clock framework `prepare_lock` and wedges the system.

## 2026-09-23 (later) — userspace workaround tool `tools/rec.py`, and the
## timing anomaly RESOLVED

### One-lap limit confirmed at both ring sizes

`/tmp/cap4.py`-style runs with explicit start:

| requested period x periods | actual | buffer_size | frames delivered |
|---|---|---|---|
| 2048 x 8 | 1920 x 8 | 15360 | 15359 |
| 2880/3000 x 16 | 2880 x 8 | 23040 | 23039 |
| 6240 x 4 | 6240 x 4 | 24960 | 24959 |
| 16320 x 4 | 16320 x 4 | 65280 | 65279 |
| 16320 x 8 | 16320 x 8 | 130560 | 130559 |

Always exactly `buffer_size - 1`. "Stops after one ring lap" is confirmed;
the limit is not a fixed byte count.

### `snd_pcm_prepare()` + `snd_pcm_start()` does NOT recover

Measured: after the -EIO, prepare+start on the same handle succeed (rc=0,
state RUNNING) but every subsequent lap yields **0 frames** and another
-EIO after the poll timeout. Repeated 8+ times.

**A full `snd_pcm_close()` + `snd_pcm_open()` DOES recover**, every time,
indefinitely, and costs only ~9-20 ms:

```
lap 0 open=0.020s prep=0 start=0 got=24959 total_elapsed=1.195
lap 1 open=0.009s prep=0 start=0 got=24959 total_elapsed=1.183
lap 2 open=0.009s prep=0 start=0 got=24959 total_elapsed=1.183
lap 3 open=0.008s prep=0 start=0 got=24959 total_elapsed=1.185
```

So continuous-ish capture in userspace = reopen the PCM per lap.

### The "2.2x slower than real time" is an alsa-lib artifact, NOT a clock bug

Blocking-mode arrival times, 6240 x 4 (buffer 24960 = 0.520 s):

```
read 1 +0.0001s 6240   read 2 +0.0001s 6240   read 3 +0.0002s 6240
read 4 +0.6049s 6239   then -EIO at +1.163s
```

and 16320 x 8 (buffer 130560 = 2.720 s):

```
7 reads at +0.000..+0.004s of 16320 each, read 8 +3.170s of 16319,
-EIO at +6.242s
```

Two facts fall out:

1. `periods - 1` periods are returned **instantly**. The last read asks
   for a full period but only `period_size - 1` frames can ever become
   available, because `q6apm_dai_pointer()` does `return ptr - 1`.
   alsa-lib therefore blocks in `poll()` until its own timeout (which
   scales with `buffer_size`, ~1.1x buffer duration), then returns the
   short count; the next read blocks for the same timeout again and that
   one returns **-EIO** (alsa-lib reports a poll timeout as -EIO).
   The wall time is thus ~2x the buffer duration for every ring size,
   which is exactly the "2.2x" that was measured. It is two poll
   timeouts, not slow audio.

2. In **non-blocking** mode the same stream hands over all 24959 frames
   in **1.4 ms**:

```
t=0.0012 avail_before=0     readi=6240
t=0.0013 avail_before=18719 readi=6240
t=0.0013 avail_before=12479 readi=6240
t=0.0014 avail_before=6239  readi=6239   total=24959
```

**Verdict: the sample rate is not slow, and there is no evidence the DSP
is clocking samples at all.** A whole ring lap (0.52 s, or 2.72 s for the
big ring) is reported as available within ~1.5 ms of `snd_pcm_start()`.
No capture engine can produce 0.52 s of audio in 1.4 ms, so what we read
is the contents of the DMA buffer at the moment the hw pointer jumps to
"full" — i.e. `q6apm_dai_prepare()` queues `periods` reads and they all
complete essentially immediately. That is also a simpler explanation for
"every sample is exactly zero" than the headset-jack routing: the buffer
is very likely never written.

Practical consequence for the workaround: **clamp the last read of each
lap to `buffer_size - 1 - got` frames.** Then no read ever waits on a
frame the pointer cannot expose, there is no poll timeout and no -EIO at
all, and a lap costs ~10 ms instead of ~2x the buffer duration.

### The tool

`tools/rec.py` in this repo (deployed to the target as `/tmp/rec.py`).
Writes a valid 48 kHz / S16_LE / stereo WAV, sets the two mixer controls
itself, loops open->prepare->start->drain->close, clamps the last read,
still handles -EIO/-EPIPE by reopening, and prints per-lap frame count,
arrival time, peak and RMS plus an explicit warning that lap boundaries
are discontinuities. `--wait-eio` reproduces the slow literal-EIO path,
`--pace` spreads laps over wall clock, `--source NAME` sweeps
`TX SMIC MUX0`.

`TX SMIC MUX0` items: ZERO, ADC0..ADC3, SWR_DMIC0..SWR_DMIC7 (13 items).

### 15 s run with `tools/rec.py` (16320 x 8 ring)

```
lap 1  frames=130559 reads=8 arrived_in=0.00468s peak=0 rms=0.00 ring limit reached
lap 2  frames=65279  reads=4 arrived_in=3.23645s peak=0 rms=0.00 err -5 Input/output error
lap 3  frames=130559 reads=8 arrived_in=0.00540s peak=0 rms=0.00 ring limit reached
lap 4  frames=130559 reads=8 arrived_in=0.00465s peak=0 rms=0.00 ring limit reached
lap 5  frames=130559 reads=8 arrived_in=0.00463s peak=0 rms=0.00 ring limit reached
lap 6  frames=130559 reads=8 arrived_in=0.00461s peak=0 rms=0.00 ring limit reached
lap 7  frames=1926   reads=1 arrived_in=0.00010s peak=0 rms=0.00 duration reached
wrote /tmp/cap15.wav  2880000 bytes, 720000 frames, 15.000 s
wall clock 6.773 s; 6 forced reopens; gaps 6, total 0.382 s, mean 0.064 s
overall peak 0 / 32767   rms 0.000
```

WAV verifies: `nchannels=2 sampwidth=2 framerate=48000 nframes=720000`.

Note lap 2: one lap in ~7 delivered only **half** the ring (65279 =
buffer/2 - 1) and then a genuine -EIO. The reopen recovery handled it.

Gap cost per lap boundary is 34-98 ms of wall clock (mean ~64 ms), which
is dominated by `snd_pcm_open()` + graph setup. A reopen can transiently
return -EBUSY while the previous graph tears down; `rec.py` retries.

### Source sweep — every source still gives exactly zero

`TX SMIC MUX0` set to each of ADC0, ADC1, ADC2, ADC3, SWR_DMIC0..7
(12 sources; ZERO not tested) with `MultiMedia3 Mixer TX_CODEC_DMA_TX_3`
on: all 13 configurations delivered a full 24959-frame lap and **peak = 0,
rms = 0**. Also tried with `ADC1..ADC4 Switch` on and
`TX_AIF1_CAP Mixer DEC0` on: still zero. Those extra controls were set
back to 0 afterwards.

**No source setting has ever produced a non-zero sample.** Combined with
the instant-ring finding above, the most likely reading is that the DMA
buffer is never written by the DSP at all, so the zeros say nothing about
the microphones.

## 2026-09-24 — IMPORTANT: entry 0 has NO sound card at all

Kernel `7.3.0-rc3-dirty #20` (built Wed Sep 23 14:18:05 UTC 2026), booted on
**GRUB entry 0**. Measured on the live machine:

```
$ arecord -l   ->  no soundcards found...
$ aplay -l     ->  no soundcards found...
$ ls /proc/asound/  ->  No such file or directory
$ lsmod | grep -E 'q6|snd|apr|gpr'  ->  nothing (only qcom_q6v5* remoteproc)
```

Cause, confirmed from the live device tree:

```
$ cat /proc/device-tree/sound/status      ->  disabled
$ cat /proc/device-tree/sound/compatible  ->  qcom,sc7280-sndcard
$ ls /proc/device-tree/sound/             ->  dai-link@0 (WCD9385 Playback)
                                              dai-link@1 (WCD9385 Capture)
$ ls .../remoteproc@3700000/glink-edge/   ->  apr   (NOT gpr)
```

So the DTB that entry 0 loads (`/casper/sc7280-samsung-galaxybook3go.dtb`)
has `sound { status = "disabled" }`, and its ADSP glink child is the legacy
**APR** node, not the **GPR** node that `snd-q6apm` / `q6apm-dai` bind to.
No `sound` platform device is ever created, so no q6 or snd module is ever
autoloaded and no card is registered.

**The audio device tree lives on a different GRUB entry.** From
`/cdrom/boot/grub/grub.cfg`:

| entry | devicetree |
|---|---|
| 0, 4 | `sc7280-samsung-galaxybook3go.dtb` (sound disabled, APR) |
| 1 | `...-minimal.dtb` |
| **2** | **`...-audio2.dtb`** + `book3go.test=audio book3go.blind=1` |
| 3 | `...-modem.dtb` |

Entry 2 is the audio entry and it runs the capture test automatically at boot.
**The audio kernel patches (0001 trigger-START move, 0002 `BOOK3GO:` printks)
cannot be exercised from entry 0 at all** — the driver they live in is never
loaded. Any "no BOOK3GO lines in dmesg" observation from entry 0 is
meaningless.

All modules are present on disk
(`/lib/modules/7.3.0-rc3-dirty/kernel/sound/soc/qcom/qdsp6/{q6apm-dai,snd-q6apm,...}.ko`,
`.../drivers/soc/qcom/apr.ko`); they simply have no device to bind to.

### What IS verifiable without booting entry 2

**Patch 0002 is physically present in the shipped modules.** `grep -a` on the
target (no `strings`/`objdump` on the image) finds exactly eight format
strings, four per module:

```
snd-q6apm.ko
  BOOK3GO: WR done token 0x%08x STATUS %u
  BOOK3GO: RD done token 0x%08x status %u data_size %u frames %u flags 0x%08x
  BOOK3GO: basic rsp opcode 0x%08x status %d token 0x%08x
  BOOK3GO: unhandled GPR opcode 0x%08x token 0x%08x
q6apm-dai.ko
  BOOK3GO: ack appl=%lu queue=%lu period=%lu avail_periods=%d state=%d
  BOOK3GO: write_async rc=%d
  BOOK3GO: rd requeue token 0x%08x rc=%d
  BOOK3GO: rd done token 0x%08x NO requeue, state=%d
```

The last two are *more* than the patch description promised: `event_handler()`
in q6apm-dai.c is instrumented too, and `rd done ... NO requeue, state=%d` is
precisely the one-ring-lap bug's fingerprint. If the 2026-09-23 "stops after
exactly `buffer_size - 1`" behaviour survives, that line firing (with the
state value) names the cause directly.

The two `default:` arms are visible as `basic rsp opcode ...` and
`unhandled GPR opcode ...`.

**Patch 0001** (`patches/0001-q6apm-dai-start-stream-from-trigger.patch`) adds
a `Q6APM_STREAM_PREPARED` state, moves `q6apm_graph_start()` + the capture
fragment queueing into a new `q6apm_dai_start_stream()` called from
`trigger(START)`, and sets `prtd->state = Q6APM_STREAM_RUNNING` *before*
`q6apm_graph_start()` — with a comment noting the re-queue race that motivates
the ordering. It also now error-checks `q6apm_read()` and stops the graph on
failure.

### audio2.dtb, statically decoded

`/sound`: `compatible = qcom,qcs6490-rb3gen2-sndcard`, `model =
SC7280-GalaxyBook3Go`, `status = okay`, three dai-links —
`VA Capture` (cpu sound-dai index **110**), `WCD Playback` (113),
`WCD Capture` (120). SoundWire buses flipped to `okay`.
So the DTB *does* ask for `device110 / VA_CODEC_DMA_TX_0`; it is the installed
**topology** that lacks it. That is unchanged evidence, not new.

### Why no measurement was taken, and what would take it

Runtime instrumentation of the patches is impossible from entry 0 and there is
no way to reach the audio DT without a reboot:

- `/sys/kernel/config/` has no `device-tree/overlays` — no `CONFIG_OF_OVERLAY`
  configfs, so the `gpr` + `sound` nodes cannot be added live.
- `journalctl --list-boots` shows a single boot; `/cdrom/results/` contains
  only `IP.txt`. No earlier entry-2 run is on the stick.

**The one experiment that settles everything: boot GRUB entry 2 once.**
It is a blind entry (`book3go.blind=1 book3go.test=audio`):
`book3go-blind.service` sleeps 60 s, runs `/cdrom/collect.sh`, which (section
54) runs `/cdrom/test-audio.sh`, which runs `/cdrom/rec.py`; output lands in
`/cdrom/results/2-HHMMSS/` on the USB stick, then it syncs, remounts `/cdrom`
ro and reboots itself. No console needed.

### Bug in the instrument's own documentation

`/cdrom/test-audio.sh` line 32 reads:

```
# Run it from a live session on entry 0 or 2:  sh /cdrom/test-audio.sh
```

**Entry 0 is impossible** — there is no card and no `/proc/asound`. On entry 0
the script's inventory step would `cat /proc/asound/cards` into an error file
and carry on. It should refuse to run when `/proc/asound` is absent, and say
entry 2 only. Note also that `verify.sh` did not catch that entry 0 ships a
DTB with `sound` disabled while the round's whole subject is audio.

### Bottom line for this round

- Real-time ratio: **not measured.** Not "bad", not "good" — unobtainable.
- `arecord`: **cannot be answered from entry 0.** `arecord -l` reports no
  soundcards; the `-EIO` failure mode cannot even be reproduced.
- `BOOK3GO:` lines: **zero fired**, because `q6apm-dai` was never loaded. This
  is *not* evidence against patch 0002.
- Playback / `q6apm_dai_ack()`: same, unreachable.
- The absence of BOOK3GO output on entry 0 must not be recorded as a negative
  result for the patches.

### Correction: entry 0 having no audio is BY DESIGN, not a build regression

`verify.sh` enforces it deliberately:

```
line 155: "=========== 1. base DTB (GRUB entry 0) must stay frozen ==========="
line 553: bad "base has a GPR child on the ADSP glink edge -- GPR belongs to
               the -audio test only"
line 555: ok  "base has no GPR child (GPR only in the -audio test)"
line 616: dt_is "$A2DTB" ... gpr compatible "qcom,gpr"  "-audio: GPR on the ADSP glink edge"
line 620: bad "-audio: APR child still present on the ADSP glink edge"
```

So the image is built exactly as intended. The error is not in the image, it
is in the assumption that a machine booted on entry 0 can exercise the audio
patches. It cannot. Any future round that wants audio evidence must boot
entry 2, and any task brief that says "a new image is booted, go measure the
audio patches" must first check which entry.

## 2026-09-24 — ENTRY 2 PRE-FLIGHT (static, no reboot)

Verdict: **entry 2 is GO.** Everything it needs is on the stick. Three
issues below would make a bad boot look like a real result; two are worth
fixing before spending the boot.

### 1. The stanza and the DTB, read back off the stick

```
menuentry "2. Test - audio: record from the microphone (automatic)" {
    linux /casper/vmlinuz boot=casper book3go.entry=2 ... book3go.blind=1 book3go.test=audio panic=20 ---
    devicetree /casper/sc7280-samsung-galaxybook3go-audio2.dtb
    initrd /casper/initrd
}
```

`/cdrom/casper/sc7280-samsung-galaxybook3go-audio2.dtb`
md5 `84dbfca2a56c61d9341277b448e6ccc9`, decoded on the target with a
purpose-written FDT parser (no `dtc` on the image):

| node | value |
|---|---|
| `/sound` compatible | `qcom,qcs6490-rb3gen2-sndcard` |
| `/sound` model | `SC7280-GalaxyBook3Go` |
| `/sound` status | **okay** |
| `/sound/va-dai-link` | `VA Capture`, cpu sound-dai **110** |
| `/sound/wcd-playback-dai-link` | `WCD Playback`, cpu sound-dai **113** |
| `/sound/wcd-capture-dai-link` | `WCD Capture`, cpu sound-dai **120** |
| `.../glink-edge/gpr` compatible | `qcom,gpr`, channel `adsp_apps` |
| `.../gpr/service@1` | `qcom,q6apm` (+ `dais`, `bedais` children) |
| `.../gpr/service@2` | `qcom,q6prm` (+ `clock-controller`) |
| APR child | absent (deleted, as `verify.sh` line 620 requires) |
| `soundwire@3210000`, `@3230000` | status **okay** (base DTB: disabled) |

The card model matches the `SC7280-GalaxyBook3Go` card 0 that the working
2026-09-23 captures ran on, so this DTB has demonstrably registered a card
before. That is the strongest single piece of go/no-go evidence.

### 2. Modules: every compatible resolves, nothing needs hand-modprobing

`modprobe -R` on the target against the real modalias strings (authoritative;
a plain grep of `modules.alias` gives false negatives because of the `C*`
wildcard form):

```
qcom,gpr                      -> apr
qcom,q6apm                    -> snd_q6apm
qcom,q6apm-dais               -> q6apm_dai
qcom,q6apm-lpass-dais         -> q6apm_lpass_dais
qcom,q6prm                    -> q6prm
qcom,q6prm-lpass-clocks       -> q6prm_clocks
qcom,qcs6490-rb3gen2-sndcard  -> snd_soc_sc8280xp
qcom,sc7280-lpass-cpu         -> snd_soc_lpass_sc7280
qcom,soundwire-v1.6.0         -> soundwire_qcom
qcom,sc7280-lpass-tx-macro    -> snd_soc_lpass_tx_macro
qcom,sc7280-lpass-rx-macro    -> snd_soc_lpass_rx_macro
qcom,sc7280-lpass-va-macro    -> snd_soc_lpass_va_macro
qcom,qcm6490-lpassaudiocc     -> lpassaudiocc_sc7280
sdw:m0217p010Dv0001c00        -> snd_soc_wcd938x_sdw
```

All present under `/lib/modules/7.3.0-rc3-dirty/` (the live squashfs). Nothing
audio-related belongs in the initrd — these load after switch_root, on
demand, from the DT. **No modprobe needs adding to the blind-boot script.**

Userspace prerequisites all present: `python3`, `amixer`, `arecord`, `aplay`,
`timeout`, `bash`, `libasound.so.2`. Stick has 517 MB free.

No `.tplg` exists anywhere on the rootfs or in
`/lib/firmware/qcom/sc7280/samsung/galaxybook3go/` (which holds only the
`.mbn`/`.elf` firmware). That is **expected**, not a defect: `snd_soc_sc8280xp`
plus audioreach take the topology from the ADSP firmware, not from a
host-loaded topology file. The `device104/113/120` list came from the DSP's
own graph, not from a file we ship.

### 3. Every way the blind boot can fail silently

The chain: `book3go.blind=1` -> `book3go-blind.service`
(`TimeoutStartSec=1500`) -> `sleep 60` -> `/cdrom/collect.sh` -> section 54
`capsh_t 600 54-test-audio` -> `bash /cdrom/test-audio.sh` -> `rec.py` ->
`/cdrom/results/2-HHMMSS/` -> `sync` -> remount ro -> `reboot -f`.

| # | failure | symptom | likelihood |
|---|---|---|---|
| a | `/cdrom` not remountable rw (FAT left dirty by an earlier unclean unmount; the fs is mounted `errors=remount-ro`) | collect.sh falls back to `/tmp/results`, prints `!! /cdrom is not writable`, and `reboot -f` destroys everything. Stick shows nothing. | **real** — the unit's own comments record this happening on 3 of 5 reboots in r92 |
| b | FAT write error mid-run | `errors=remount-ro` kicks in, result dir exists but is truncated with no marker | low |
| c | collect.sh exceeds `TimeoutStartSec=1500` | systemd skips `ExecStartPost=/bin/sync` but still runs `ExecStopPost` reboot — the unit destroys the evidence it exists to preserve | low (budget is 60 s sleep plus a ~600 s cap on section 54) |
| d | section 54 hits its own `timeout -k 5 600` | `54-test-audio.txt` ends mid-file; the header line warns "if this file ends early, the test took the machine down" | low |
| e | **console printk storm** — see below | softlockup/hung_task panic -> `panic=20` reboot -> partial or no results | **the one I would actually guard against** |
| f | `rec.py` delivers 0 frames | `01-capture.txt` contains **no `x real time` line at all** (the ratio print sits inside `if deliv > 0:`). An absent ratio is then ambiguous between "no card" and "zero frames", which the brief says are different verdicts | certain, if 0 frames |
| g | `rec.py --device` default `hw:0,2` is hardcoded | if PCM numbering shifts it fails or reads the wrong PCM. Recoverable after the fact only because `00-inventory.txt` dumps `/proc/asound/pcm` | low |

#### (e) is the one worth acting on

`collect.sh` raises the console loglevel with `dmesg -n 7` immediately before
running the test, and entry 2 boots `loglevel=7`. Patch 0002's lines are
`dev_info` = KERN_INFO = 6, so **every BOOK3GO line will be drawn into the
1920x1080 framebuffer**. By this repo's own measurement (grub.cfg header):

```
a line that is PRINTED to the consoles   6.787 ms
a line that only lands in the ring       0.125 ms
```

That is 54x. Patch 0002 logs one line per RD-done fragment, from the GPR rx
workqueue. A normal 3 s capture is ~25 fragments (harmless). A runaway — which
is precisely the failure this instrumentation exists to catch — is thousands
of lines at 6.8 ms each, inside a workqueue, on a kernel booted
`nmi_watchdog=panic softlockup_panic=1 hung_task_panic=1 panic=20`. The
instrument could reboot the machine before it writes its own result.

**Fix (one line, judgment call for the user): make `test-audio.sh` do
`dmesg -n 4` rather than inheriting collect.sh's `dmesg -n 7`.** Nothing is
lost — the ring records every message regardless of console loglevel, and the
script collects its lines with `dmesg | grep -F 'BOOK3GO:'`, which reads the
ring. The `dmesg -n 7` in collect.sh section 54 was added (r89) so that a
*silent death* left "remote processor is now up" in ramoops; for this
particular test it is counterproductive.

### 4. The line-32 defect: the script PROCEEDS, it does not abort

`/cdrom/test-audio.sh` line 32: `# Run it from a live session on entry 0 or 2`.
Entry 0 is impossible. And the script runs `set -u` only — **no `set -e`, and
no `/proc/asound` guard anywhere**. On a wrong-entry boot it produces a
confusing *partial* result rather than a clean error:

- `00-inventory.txt` = three "No such file or directory" lines
- `01-capture.txt` = `lap 1: snd_pcm_open hw:0,2: ...` and **no ratio line**
- `03-book3go.txt` = empty, and the script then prints, in full:

```
  NONE. Either the kernel lacks patch 0002, or the driver reached
  none of the instrumented paths. Check: dmesg | grep -c q6apm
```

Both of those stated alternatives are **false** on entry 0 — the kernel does
have patch 0002, and the driver was never loaded at all. That message actively
invites the wrong conclusion; it is the exact trap this investigation nearly
fell into. Recommended (user's call, nothing edited):

1. line 32 becomes "Run it from entry 2. Entry 0's DTB has sound disabled."
2. add at the top a guard: if `/proc/asound` is absent, print
   "FATAL: no /proc/asound - wrong GRUB entry? audio needs entry 2
   (audio2.dtb); entries 0 and 4 ship sound status=disabled" and exit 3.
3. add a third alternative to the "NONE" text: "...or the audio driver was
   never loaded — check `ls /proc/asound` and
   `/proc/device-tree/sound/status`."
4. make `rec.py` print `that is N/A - 0 frames delivered` instead of omitting
   the ratio line entirely, so its absence can never be confused with a card
   that was never there.

### 5. Entry 2 will NOT settle the modem question

Checked directly. `remoteproc@4080000` (`qcom,sc7280-mpss-pas`):

| DTB | MPSS status |
|---|---|
| base (entries 0, 4) | disabled |
| **audio2 (entry 2)** | **disabled** |
| modem (entry 3) | okay |

So MPSS is off on entry 2, and the QRTR-announce/HELLO question needs its own
boot on entry 3. One reboot buys audio only. (ADSP, WPSS and CDSP are `okay`
on all three.)
