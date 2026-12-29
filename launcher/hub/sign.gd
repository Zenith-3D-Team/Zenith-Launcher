extends SceneTree
## RSA for hub.py, which runs it headless: Python's standard library has none, and Godot's Crypto is what the launcher
## checks the catalogue with (launcher/app/scripts/core/catalog.gd).
##   -- keygen <private.pem> <public.pub> <bits>
##   -- sign <private.pem> <file> <out: base64 of the signature>
##   -- public <private.pem> <public.pub>
##   -- verify <public.pub> <file> <base64 file>


func _init() -> void:
	quit(_run(OS.get_cmdline_user_args()))


func _run(args: PackedStringArray) -> int:
	if args.size() != 4 and not (args.size() == 3 and args[0] == "public"):
		printerr("sign.gd: wrong arguments")
		return 2
	var crypto := Crypto.new()
	if args[0] == "keygen":
		var made := crypto.generate_rsa(int(args[3]))
		if made == null or made.save(args[1]) != OK or made.save(args[2], true) != OK:
			return _fail("the key pair couldn't be made")
		return 0
	var key := CryptoKey.new()
	if key.load(args[1], args[0] == "verify") != OK:
		return _fail("the key can't be read")
	if args[0] == "public":
		return 0 if key.save(args[2], true) == OK else _fail("the public key couldn't be written")
	var hash_bytes := FileAccess.get_sha256(args[2]).hex_decode()
	if hash_bytes.size() != 32:
		return _fail("the file to sign can't be read")
	if args[0] == "sign":
		var signature := crypto.sign(HashingContext.HASH_SHA256, hash_bytes, key)
		var out := FileAccess.open(args[3], FileAccess.WRITE)
		if signature.is_empty() or out == null:
			return _fail("signing failed")
		out.store_string(Marshalls.raw_to_base64(signature))
		out.close()
		return 0
	if args[0] == "verify":
		var given := Marshalls.base64_to_raw(FileAccess.get_file_as_string(args[3]).strip_edges())
		return 0 if crypto.verify(HashingContext.HASH_SHA256, hash_bytes, given, key) else _fail("the signature doesn't match")
	return _fail("unknown command " + args[0])


func _fail(why: String) -> int:
	printerr("sign.gd: ", why)
	return 1
