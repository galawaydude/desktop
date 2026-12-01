#!/usr/bin/env python3
# Single source for the symbol picker (symbols.json) and the Compose key
# sequences (~/.XCompose block). Edit SYMBOLS, then run: ./symbols.py
import json, os, re

# glyph, name, extra search words, compose keys after Compose ("" = picker only)
GREEK = [
    ("α","alpha","a"),("β","beta","b"),("γ","gamma","g"),("δ","delta","d"),
    ("ε","epsilon","e"),("ζ","zeta","z"),("η","eta","h"),("θ","theta","q"),
    ("ι","iota","i"),("κ","kappa","k"),("λ","lambda","l"),("μ","mu","m"),
    ("ν","nu","n"),("ξ","xi","x"),("ο","omicron","o"),("π","pi","p"),
    ("ρ","rho","r"),("σ","sigma","s"),("τ","tau","t"),("υ","upsilon","u"),
    ("φ","phi","f"),("χ","chi","c"),("ψ","psi","y"),("ω","omega","w"),
    ("ς","final sigma","j"),("ϑ","theta variant","J"),("ϕ","phi variant","v"),
    ("ϵ","epsilon variant lunate","E"),
    ("Γ","Gamma capital","G"),("Δ","Delta capital","D"),("Θ","Theta capital","Q"),
    ("Λ","Lambda capital","L"),("Ξ","Xi capital","X"),("Π","Pi capital","P"),
    ("Σ","Sigma capital","S"),("Υ","Upsilon capital","U"),("Φ","Phi capital","F"),
    ("Ψ","Psi capital","Y"),("Ω","Omega capital ohm","W"),
]
MATH = [
    # sets
    ("∪","union","cup set","u"),("∩","intersection","cap set","n"),
    ("∈","element of","in member set","e"),("∉","not element of","not in set","E"),
    ("⊂","subset","set","s"),("⊆","subset or equal","subseteq set","S"),
    ("⊃","superset","set","p"),("⊇","superset or equal","supseteq set","P"),
    ("∅","empty set","null emptyset","0"),("∖","set minus","difference setminus","\\"),
    ("ℕ","naturals","natural numbers N","N"),("ℤ","integers","Z","Z"),
    ("ℚ","rationals","Q","Q"),("ℝ","reals","real numbers R","R"),("ℂ","complex numbers","C","C"),
    # logic
    ("∀","for all","forall universal","a"),("∃","there exists","exists existential","x"),
    ("∄","does not exist","nexists","X"),("∧","and","logical and wedge","&"),
    ("∨","or","logical or vee","|"),("¬","not","logical negation","!"),
    ("⊤","top","true tautology","t"),("⊥","bottom perpendicular","false perp","T"),
    ("⊢","proves","turnstile entails",""),("⊨","models","double turnstile",""),
    ("∴","therefore","",""),("∵","because","since",""),
    # calculus / analysis
    ("∞","infinity","inf","i"),("∂","partial","partial derivative","d"),
    ("∇","nabla","del gradient","D"),("∫","integral","int","I"),
    ("∬","double integral","",""),("∮","contour integral","oint",""),
    ("√","square root","sqrt radical","r"),("∛","cube root","",""),
    ("∑","summation","sum sigma","+"),("∏","product","prod pi","*"),
    ("∆","increment","delta change",""),("ℓ","script l","ell",""),("ℏ","h bar","planck hbar",""),
    # relations and operators
    ("≡","identical","equivalent congruent triple equals","3"),
    ("≈","approximately","approx almost equal","~"),("≠","not equal","neq","/"),
    ("≤","less or equal","leq",""),("≥","greater or equal","geq",""),
    ("≪","much less","",""),("≫","much greater","",""),
    ("∝","proportional","propto varies","%"),("±","plus minus","pm",""),("∓","minus plus","mp",""),
    ("×","times","multiply cross","period"),("÷","divide","division",":"),
    ("·","dot","cdot middle dot",","),("∘","compose","circle ring composition","o"),
    ("⊕","direct sum","xor oplus circled plus",""),("⊗","tensor","otimes circled times",""),
    ("°","degree","deg",""),("′","prime","minute",""),("″","double prime","second",""),
    ("∠","angle","",""),("∥","parallel","",""),("⊥","perpendicular","perp",""),
    ("⌊","floor left","",""),("⌋","floor right","",""),("⌈","ceiling left","ceil",""),("⌉","ceiling right","ceil",""),
    ("⟨","angle bracket left","langle",""),("⟩","angle bracket right","rangle",""),
    ("ℵ","aleph","cardinal",""),("‰","per mille","",""),
    # arrows
    ("→","right arrow","to implies maps","->"),("←","left arrow","gets","<-"),
    ("↔","left right arrow","bidirectional","<>"),("⇒","implies","double right arrow","=>"),
    ("⇐","implied by","double left arrow",""),("⇔","if and only if","iff double arrow","<=>"),
    ("↦","maps to","mapsto",""),("↑","up arrow","",""),("↓","down arrow","",""),
    # superscripts / subscripts
    ("²","squared","superscript 2",""),("³","cubed","superscript 3",""),("ⁿ","superscript n","",""),
    ("⁻¹","inverse","superscript minus one",""),("₀","subscript 0","",""),("₁","subscript 1","",""),
    ("₂","subscript 2","",""),("ₙ","subscript n","",""),
]

KEYSYM = {"\\":"backslash","&":"ampersand","|":"bar","!":"exclam","+":"plus","*":"asterisk",
          "~":"asciitilde","/":"slash","%":"percent",":":"colon",",":"comma","-":"minus",
          ">":"greater","<":"less","=":"equal","period":"period","lt":"less equal","gt":"greater equal"}

def keys(seq):
    if seq in KEYSYM: return KEYSYM[seq].split()
    return [KEYSYM.get(c, c) for c in seq]

def label(prefix, seq):
    shown = {"period":".", "lt":"<=", "gt":">="}.get(seq, seq)
    return prefix + " " + " ".join(shown) if seq not in ("lt","gt","period") else prefix + " " + " ".join(shown)

entries, compose = [], []
for glyph, name, key in GREEK:
    entries.append({"s":glyph,"n":name,"k":"greek "+name,"c":"g "+key})
    compose.append((["g", key], glyph, name))
for glyph, name, extra, seq in MATH:
    c = ""
    if seq:
        c = "x " + " ".join({"period":".","lt":"<=","gt":">="}.get(seq, seq) if seq in ("period","lt","gt") else seq)
        compose.append((["x"] + keys(seq), glyph, name))
    entries.append({"s":glyph,"n":name,"k":(name+" "+extra).strip(),"c":c})

here = os.path.dirname(os.path.abspath(__file__))
with open(os.path.join(here, "symbols.json"), "w") as f:
    json.dump(entries, f, ensure_ascii=False, indent=0)

begin, end = "# >>> galawaydude.symbols (generated by symbols.py) >>>", "# <<< galawaydude.symbols <<<"
block = [begin, "# Greek: Compose g <letter>.  Math: Compose x <key>.  Picker: Super+Ctrl+M"]
for ks, glyph, name in compose:
    block.append('<Multi_key> ' + " ".join("<%s>" % k for k in ks) + ' : "%s" # %s' % (glyph, name))
block.append(end)
path = os.path.expanduser("~/.XCompose")
text = open(path).read() if os.path.exists(path) else ""
text = re.sub(re.escape(begin) + r".*?" + re.escape(end) + r"\n?", "", text, flags=re.S).rstrip("\n")
with open(path, "w") as f:
    f.write(text + "\n\n" + "\n".join(block) + "\n")
print(f"{len(entries)} symbols, {len(compose)} compose sequences")
