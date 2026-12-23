from pathlib import Path
import sys
here=Path(__file__).resolve().parent
text=(here/'locked-panel.sh').read_text()
if sys.argv[1:]!=['--locked-cycle']:raise SystemExit('explicit --locked-cycle')
text=text.replace('mode=observe','mode=locked-cycle')
text=text.replace('for e in kgsl_gen7_irq_status','for e in kgsl_context_create kgsl_context_destroy kgsl_gen7_irq_status')
text=text.replace('faults start',(here/'ctx-role.sh').read_text()+'\nfaults start')
text=text.replace('while [ "$i" -lt 23 ];do','while [ "$i" -lt 8 ];do').replace(' sample ||break',' diff_ctx\n sample ||break')
text=text.replace('echo 0 >"$inst/tracing_on"\nthreads','echo 0 >"$inst/tracing_on"\necho "final_contexts=$(baseline|wc -l)"\nthreads')
print(text)
