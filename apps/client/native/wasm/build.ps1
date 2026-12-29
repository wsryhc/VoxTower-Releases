param([string]$Clang='clang')
$ErrorActionPreference='Stop'
Push-Location "$PSScriptRoot\.."
try {
 $sources=@('denoise','rnn','rnn_data','pitch','celt_lpc','kiss_fft')|ForEach-Object {"rnnoise/src/$_.c"}
 & $Clang --target=wasm32 -ffreestanding -mbulk-memory -O3 -nostdlib -Iwasm -Irnnoise/include @sources wasm/processor.c '-Wl,--no-entry,--export=init,--export=process,--export=reset,--allow-undefined,--strip-all' -o wasm/rnnoise.wasm
 if($LASTEXITCODE){throw 'RNNoise compilation failed'}
}finally{Pop-Location}
