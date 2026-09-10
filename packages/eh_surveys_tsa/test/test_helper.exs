# The oracle comparison in `EhSurveys.Tsa.OracleTest` needs OTP's undocumented
# CMS module, which ships on OTP 28 and not on OTP 27. Excluding it by tag
# where it is absent keeps the run green on both releases *and* keeps the
# absence visible: the same file asserts which situation the release is in, so
# a suite that quietly stopped comparing is not a suite that quietly passed.
ExUnit.start(exclude: [oracle: false])
