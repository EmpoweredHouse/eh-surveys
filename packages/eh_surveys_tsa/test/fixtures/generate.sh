#!/usr/bin/env bash
# Generates this package's fixture set with OpenSSL acting as a timestamp
# authority. Committed output, re-runnable input: a reader with OpenSSL 3.5 or
# newer can regenerate every byte, and a reader without it can still run the
# whole verification suite.
#
# Everything here is offline and disposable. The point of generating rather
# than downloading is the case the level exists for: no public authority can
# hand you a token whose signer certificate has *already* expired, because
# theirs are valid for years and the test would have to wait. So `stale` is
# signed by a certificate whose validity window is a few seconds wide — the
# script waits for it to close before finishing, and every later run of the
# suite meets a genuinely expired signer holding a token whose `genTime` falls
# inside the window it was valid for. Which is the situation a record actually
# reaches.
#
# Three tokens over fixed bytes, because they answer different questions:
#
#   live   certReq true, signer and intermediate embedded, signer valid now
#   stale  certReq true, signer embedded, signer expired
#   bare   certReq false, no certificates at all — verifiable from an archive
#          alone or not at all
#
# And two more over one record's digest rather than over `payload.bin`:
#
#   stamp1 the first stamp, by the signer that then expired
#   stamp2 the re-stamp, by a signer that has not
#
# The root spans 2019 to 2046 so that a token stamped today verifies both at
# wall-clock now and at its own genTime, and so that withholding the root is a
# failure about the archive rather than about the calendar.
#
# What this script cannot produce is in `interop.tst`, which came from one
# request to a public authority in `M29` and is committed beside these: RFC
# 2634's ESS attribute rather than RFC 5035's, ECDSA on P-521, no stated
# accuracy, and a root in no operating-system trust store. One independent
# implementation is not interoperability.
set -euo pipefail

cd "$(dirname "$0")"
out=$PWD
# Two levels up: the fixtures live under `test/`, and the digest below comes
# from the package's own test support.
project=$(cd ../.. && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"

mkdir -p newcerts
: > index.txt
echo 1000 > serial
echo 01 > tsaserial

cat > openssl.cnf <<'CNF'
[ ca ]
default_ca = CA_default

[ CA_default ]
dir             = .
database        = ./index.txt
new_certs_dir   = ./newcerts
serial          = ./serial
default_md      = sha256
policy          = policy_any
email_in_dn     = no
rand_serial     = no
unique_subject  = no

[ policy_any ]
commonName         = supplied
countryName        = optional
organizationName   = optional

[ ca_ext ]
basicConstraints       = critical,CA:TRUE
keyUsage               = critical,keyCertSign,cRLSign
subjectKeyIdentifier   = hash

[ sub_ca_ext ]
basicConstraints       = critical,CA:TRUE,pathlen:0
keyUsage               = critical,keyCertSign,cRLSign
subjectKeyIdentifier   = hash
authorityKeyIdentifier = keyid

[ tsa_ext ]
basicConstraints       = critical,CA:FALSE
keyUsage               = critical,digitalSignature
extendedKeyUsage       = critical,timeStamping
subjectKeyIdentifier   = hash
authorityKeyIdentifier = keyid

# The two ways a TSA certificate can be wrong, and RFC 3161 §2.3 forbids both.
# `loose` marks `extKeyUsage` non-critical, which is the *quiet* mistake: OTP
# hands an unrecognised critical extension back to the caller and silently
# accepts a non-critical one, so a verifier that did not check for itself would
# accept this. `broad` is critical and declares a second purpose, which makes
# the same certificate a TLS server key. Neither can be downloaded from an
# authority that is doing its job.
[ tsa_loose_ext ]
basicConstraints       = critical,CA:FALSE
keyUsage               = critical,digitalSignature
extendedKeyUsage       = timeStamping
subjectKeyIdentifier   = hash
authorityKeyIdentifier = keyid

[ tsa_broad_ext ]
basicConstraints       = critical,CA:FALSE
keyUsage               = critical,digitalSignature
extendedKeyUsage       = critical,timeStamping,serverAuth
subjectKeyIdentifier   = hash
authorityKeyIdentifier = keyid

[ tsa ]
default_tsa = tsa_config

[ tsa_config ]
serial                  = ./tsaserial
signer_digest           = sha256
default_policy          = 1.3.6.1.4.1.99999.30.1
digests                 = sha256, sha384, sha512
accuracy                = secs:1, millisecs:500
clock_precision_digits  = 3
ordering                = yes
tsa_name                = yes
ess_cert_id_chain       = yes
CNF

quiet() { "$@" >/dev/null 2>&1; }

# `openssl req -x509 -not_before/-not_after` arrived in OpenSSL 3.5. Without it
# the root would be issued valid from today, and the documented property that
# it spans 2019 to 2046 would quietly stop holding — so the withholding results
# would start depending on the calendar. `quiet` would have swallowed the
# unknown-option error, so the check is explicit and the message says what to
# do about it.
if ! openssl req -help 2>&1 | grep -q -- '-not_before'; then
  echo "fixtures: FAILED — this needs OpenSSL 3.5 or newer for -not_before/-not_after" >&2
  echo "fixtures: found $(openssl version)" >&2
  exit 1
fi

echo "fixtures: root"
quiet openssl req -x509 -newkey rsa:2048 -nodes -keyout root.key -out root.crt \
  -config openssl.cnf -extensions ca_ext \
  -subj "/C=PL/O=eh_surveys fixtures/CN=eh_surveys Fixture Root CA" \
  -not_before 20190101000000Z -not_after 20460101000000Z

# Asserted rather than assumed: everything below rests on the root being valid
# at both the token's genTime and at whatever "now" a later run happens to be.
for boundary in 2019 2046; do
  openssl x509 -in root.crt -noout -dates | grep -q "$boundary" || {
    echo "fixtures: FAILED — the root does not span 2019 to 2046" >&2
    openssl x509 -in root.crt -noout -dates >&2
    exit 1
  }
done

echo "fixtures: intermediate"
quiet openssl req -newkey rsa:2048 -nodes -keyout sub.key -out sub.csr \
  -subj "/C=PL/O=eh_surveys fixtures/CN=eh_surveys Fixture Issuing CA"
quiet openssl ca -batch -config openssl.cnf -keyfile root.key -cert root.crt \
  -extensions sub_ca_ext -notext -in sub.csr -out sub.crt \
  -startdate 20190601000000Z -enddate 20440601000000Z

for signer in live stale loose broad direct; do
  quiet openssl req -newkey rsa:2048 -nodes -keyout "$signer.key" -out "$signer.csr" \
    -subj "/C=PL/O=eh_surveys fixtures/CN=eh_surveys Fixture TSA ($signer)"
done

echo "fixtures: signer valid for ten years"
quiet openssl ca -batch -config openssl.cnf -keyfile sub.key -cert sub.crt \
  -extensions tsa_ext -notext -in live.csr -out live.crt -days 3650

# Ahead of the six-second window below, and that is the whole reason it is
# here rather than beside the tokens it feeds. Compiling the project and
# running it takes longer than six seconds on a cold build, so computing the
# digest *inside* the window would push `stamp1`'s `genTime` past the moment
# its signer stops being valid — and the fixture set would then be one whose
# central claim is false, produced by a script that looked like it worked.
echo "fixtures: the digest of a record built by the library"
# Compiled first, and only the last line taken: `mix run` prints "Compiling 2
# files" on stdout when anything is stale, and the first version of this line
# captured that too. The length check below is what caught it, which is why it
# is a check and not a comment.
digest=$(
  cd "$project" &&
    MIX_ENV=test mix compile >/dev/null 2>&1 &&
    MIX_ENV=test mix run --no-start -e 'IO.puts(EhSurveys.Tsa.TestRecord.digest())' 2>/dev/null |
    tail -n 1
)
hex=${digest#sha256:}
if [ ${#hex} -ne 64 ]; then
  echo "fixtures: FAILED — expected a sha256 tagged digest, got '$digest'" >&2
  exit 1
fi
echo "fixtures: record digest $digest"


# Six seconds wide. `genTime` lands inside it; `notAfter` is in the past by the
# time anything verifies the token, and stays there. `window_opened` is what
# the check further down measures against, so that a slow machine produces a
# clear failure here rather than a fixture set whose central claim is false.
window_seconds=6
window_opened=$SECONDS
start=$(date -u +%Y%m%d%H%M%SZ)
end=$(date -u -v+${window_seconds}S +%Y%m%d%H%M%SZ 2>/dev/null ||
  date -u -d "+${window_seconds} seconds" +%Y%m%d%H%M%SZ)
echo "fixtures: signer valid $start to $end"
quiet openssl ca -batch -config openssl.cnf -keyfile sub.key -cert sub.crt \
  -extensions tsa_ext -notext -in stale.csr -out stale.crt \
  -startdate "$start" -enddate "$end"

echo "fixtures: signers that are wrong in the two ways RFC 3161 forbids"
quiet openssl ca -batch -config openssl.cnf -keyfile sub.key -cert sub.crt \
  -extensions tsa_loose_ext -notext -in loose.csr -out loose.crt -days 3650
quiet openssl ca -batch -config openssl.cnf -keyfile sub.key -cert sub.crt \
  -extensions tsa_broad_ext -notext -in broad.csr -out broad.crt -days 3650

# A signer issued by the root rather than by the intermediate, and a second
# self-signed certificate carrying the root's own distinguished name. Together
# they are a chain that can be climbed for ever: each is the other's issuer by
# name, so `climb/5` alternates between them until its budget runs out. That is
# a real-world hazard rather than an invented one — a re-keyed CA reissues its
# own certificate under the same name — and it is the only way to reach the
# bound that stops an unbounded walk over host-supplied material.
echo "fixtures: a signer under the root, and a twin of the root"
quiet openssl ca -batch -config openssl.cnf -keyfile root.key -cert root.crt \
  -extensions tsa_ext -notext -in direct.csr -out direct.crt -days 3650
quiet openssl req -x509 -newkey rsa:2048 -nodes -keyout twin.key -out twin.crt \
  -config openssl.cnf -extensions ca_ext \
  -subj "/C=PL/O=eh_surveys fixtures/CN=eh_surveys Fixture Root CA" \
  -not_before 20190101000000Z -not_after 20460101000000Z

# The bytes being stamped stand in for a record's canonical bytes. The
# re-stamp fixtures below are over a real record's digest; these three only
# need bytes that are stable, so that the imprint in the token can be checked
# against them by anyone.
printf 'eh_surveys fixtures: these bytes stand in for canonical bytes\n' > payload.bin

echo "fixtures: tokens"
quiet openssl ts -query -data payload.bin -sha256 -cert -out withcert.tsq
quiet openssl ts -query -data payload.bin -sha256 -out nocert.tsq

quiet openssl ts -reply -config openssl.cnf -queryfile withcert.tsq \
  -inkey live.key -signer live.crt -chain sub.crt -out live.tsr
quiet openssl ts -reply -config openssl.cnf -queryfile withcert.tsq \
  -inkey stale.key -signer stale.crt -out stale.tsr
quiet openssl ts -reply -config openssl.cnf -queryfile nocert.tsq \
  -inkey live.key -signer live.crt -out bare.tsr

# The re-stamp, in two files. Two tokens over one record's immutable bytes,
# from two signers: `stamp1` by the signer that is about to expire, `stamp2`
# the re-stamp taken later by one that has not. That is the whole long-term
# story — the record never moves, and what is added beside it is a second
# token over the same digest, exactly as `canon-v1` §7.5 already requires of a
# second digest.
#
# The digest comes from the library rather than from this script, because the
# claim is about a record's own bytes and a digest this script computed would
# be a digest of something else. `EhSurveys.Tsa.TestRecord` is deterministic
# and is a `:timestamped` record built through the documented API, so the
# committed tokens keep matching it — and stop matching loudly if the core's
# encoder ever moves.
quiet openssl ts -query -digest "$hex" -sha256 -cert -out record.tsq
quiet openssl ts -reply -config openssl.cnf -queryfile record.tsq \
  -inkey stale.key -signer stale.crt -out stamp1.tsr
quiet openssl ts -reply -config openssl.cnf -queryfile record.tsq \
  -inkey live.key -signer live.crt -chain sub.crt -out stamp2.tsr

for n in live stale bare stamp1 stamp2; do
  quiet openssl ts -reply -in "$n.tsr" -out "$n.tst" -token_out
done

# The claim the whole fixture set exists for: `stale` and `stamp1` were stamped
# while their signer was still valid. `openssl ts -reply` signs with whatever
# key it is given and never checks, so a window that closed before the tokens
# were made would produce a set that looks fine here and fails every
# verification later, at a distance from the cause.
#
# Checked by elapsed seconds rather than by parsing a `genTime`: the two `date`
# implementations this script has to run under disagree about how to read one,
# and a check whose portability is doubtful is worse than no check because it
# fails for the wrong reason. Everything between issuing the signer and
# emitting the last token it signed is inside `$window`.
elapsed=$((SECONDS - window_opened))
if [ "$elapsed" -ge "$window_seconds" ]; then
  echo "fixtures: FAILED — the stale signer's window is ${window_seconds}s and stamping took ${elapsed}s," >&2
  echo "fixtures: so its tokens may carry a genTime after it stopped being valid." >&2
  openssl x509 -in stale.crt -noout -dates >&2
  exit 1
fi

echo "fixtures: waiting for the stale signer to expire"
sleep $((window_seconds + 1))
if openssl x509 -in stale.crt -noout -checkend 0 >/dev/null 2>&1; then
  echo "fixtures: FAILED — the stale signer is still valid; criterion 4 needs it expired" >&2
  exit 1
fi

for f in root.crt sub.crt live.crt stale.crt loose.crt broad.crt direct.crt twin.crt \
         payload.bin \
         withcert.tsq nocert.tsq record.tsq \
         live.tsr stale.tsr bare.tsr stamp1.tsr stamp2.tsr \
         live.tst stale.tst bare.tst stamp1.tst stamp2.tst; do
  cp "$f" "$out/$f"
done
printf '%s\n' "$digest" > "$out/record-digest.txt"

# No private key leaves the temporary directory. Nothing here can sign again,
# which is the property that makes committing the fixtures safe.
echo "fixtures: written to $out"
