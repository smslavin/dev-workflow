# Flattens JSON on stdin into one line per scalar: <path><TAB><value>.
# A path joins object keys and array indexes with dots: protected.0.reason.
# Strings decode \" \\ \/ and ASCII \uXXXX; \n \t \r \b \f stay escaped, so
# every value stays on one line. Portable across macOS awk, gawk and mawk:
# no gawk extensions, bash 3.2-era tools only. Malformed input stops quietly.

function hexval(h,   i, n, c) {
  n = 0
  for (i = 1; i <= length(h); i++) {
    c = index("0123456789abcdef", tolower(substr(h, i, 1)))
    if (c == 0) return -1
    n = n * 16 + c - 1
  }
  return n
}

function unescape(s,   out, i, nx, code) {
  out = ""
  while ((i = index(s, "\\")) > 0) {
    out = out substr(s, 1, i - 1)
    nx = substr(s, i + 1, 1)
    if (nx == "\"" || nx == "\\" || nx == "/") {
      out = out nx; s = substr(s, i + 2)
    } else if (nx == "u") {
      code = hexval(substr(s, i + 2, 4))
      if (code >= 32 && code < 127) out = out sprintf("%c", code)
      else out = out "\\u" substr(s, i + 2, 4)
      s = substr(s, i + 6)
    } else {
      out = out "\\" nx; s = substr(s, i + 2)
    }
  }
  return out s
}

function path(   d, p) {
  p = ""
  for (d = 1; d <= depth; d++) p = p (d > 1 ? "." : "") (kind[d] == "{" ? key[d] : idx[d])
  return p
}

function after_value() {
  if (depth == 0) return
  if (kind[depth] == "{") want_key[depth] = 1
  else idx[depth]++
}

function scalar(v) {
  if (depth > 0 && kind[depth] == "{" && want_key[depth]) {
    key[depth] = v; want_key[depth] = 0
    return
  }
  if (depth > 0) print path() "\t" v
  after_value()
}

{ buf = buf $0 "\n" }

END {
  s = buf
  depth = 0
  while (length(s) > 0) {
    if (match(s, /^[ \t\r\n,:]+/)) { s = substr(s, RLENGTH + 1); continue }
    c = substr(s, 1, 1)
    if (c == "{" || c == "[") {
      depth++; kind[depth] = c; idx[depth] = 0; key[depth] = ""; want_key[depth] = (c == "{")
      s = substr(s, 2)
    } else if (c == "}" || c == "]") {
      depth--; after_value(); s = substr(s, 2)
    } else if (c == "\"") {
      if (!match(s, /^"(\\.|[^"\\])*"/)) exit
      scalar(unescape(substr(s, 2, RLENGTH - 2))); s = substr(s, RLENGTH + 1)
    } else if (match(s, /^(-?[0-9][-+0-9.eE]*|true|false|null)/)) {
      scalar(substr(s, 1, RLENGTH)); s = substr(s, RLENGTH + 1)
    } else {
      exit
    }
  }
}
