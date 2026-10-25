# book3go: NPU (CDSP Hexagon v68 HTP) library paths for a user-installed QAIRT/QNN SDK.
# Does nothing until /opt/qcom/aisdk exists with libs in it (see /opt/qcom/README).
# QAIRT_ROOT may be preset to another SDK location.
: "${QAIRT_ROOT:=/opt/qcom/aisdk}"
if [ -d "$QAIRT_ROOT" ]; then
    export QAIRT_ROOT QNN_SDK_ROOT="${QNN_SDK_ROOT:-$QAIRT_ROOT}"
    _b3g_lib=
    for _d in "$QAIRT_ROOT/lib/aarch64-oe-linux-gcc11.2" "$QAIRT_ROOT/lib/aarch64-ubuntu-gcc9.4" "$QAIRT_ROOT/lib"; do
        if [ -d "$_d" ]; then _b3g_lib="$_d"; break; fi
    done
    if [ -n "$_b3g_lib" ]; then
        case ":${LD_LIBRARY_PATH}:" in *":$_b3g_lib:"*) ;; *) export LD_LIBRARY_PATH="$_b3g_lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" ;; esac
    fi
    # DSP side: v68 skels first, then the system CDSP dir (fastrpc_shell_3 etc.)
    _b3g_dsp=
    for _d in "$QAIRT_ROOT/lib/hexagon-v68/unsigned" "$QAIRT_ROOT/lib/hexagon-v68"; do
        if [ -d "$_d" ]; then _b3g_dsp="$_d"; break; fi
    done
    if [ -n "$_b3g_dsp" ]; then
        export ADSP_LIBRARY_PATH="$_b3g_dsp;/usr/share/qcom/dsp/cdsp${ADSP_LIBRARY_PATH:+;$ADSP_LIBRARY_PATH}"
    fi
    [ -d "$QAIRT_ROOT/bin/aarch64-oe-linux-gcc11.2" ] && case ":$PATH:" in *":$QAIRT_ROOT/bin/aarch64-oe-linux-gcc11.2:"*) ;; *) PATH="$QAIRT_ROOT/bin/aarch64-oe-linux-gcc11.2:$PATH" ;; esac
    unset _b3g_lib _b3g_dsp _d
fi
