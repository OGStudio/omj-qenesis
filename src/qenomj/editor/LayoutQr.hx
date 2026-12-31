package qenomj.editor;

import haxe.io.Bytes;

/** Encodes URLs as QR codes with medium error correction. See LICENSE for the Nayuki notice. */
class LayoutQr {
	/** Caps symbol density so modules stay readable in the share dialog. */
	static inline final MAX_VERSION = 15;
	static final ECC_LENGTH = [0, 10, 16, 26, 18, 24, 16, 18, 22, 22, 26, 30, 22, 22, 24, 24];
	static final BLOCK_COUNT = [0, 1, 1, 1, 2, 2, 4, 4, 4, 5, 5, 5, 8, 9, 9, 10];
	static final CODEWORDS = [0, 26, 44, 70, 100, 134, 172, 196, 242, 292, 346, 404, 466, 532, 581, 655];

	/** Returns a row-major matrix of dark modules, or null when the URL is too long. */
	public static function encode(url:String):Null<Array<Array<Bool>>> {
		var bytes = Bytes.ofString(url);
		if (bytes.length > CODEWORDS[MAX_VERSION] - ECC_LENGTH[MAX_VERSION] * BLOCK_COUNT[MAX_VERSION] - 3)
			return null;
		var needsEci = false;
		for (i in 0...bytes.length)
			if (bytes.get(i) >= 128) {
				needsEci = true;
				break;
			}
		for (version in 1...MAX_VERSION + 1) {
			var countBits = version < 10 ? 8 : 16;
			var dataCapacity = CODEWORDS[version] - ECC_LENGTH[version] * BLOCK_COUNT[version];
			var bitLength = (needsEci ? 12 : 0) + 4 + countBits + bytes.length * 8;
			if (bitLength <= dataCapacity * 8) {
				var bits = new QrBits(dataCapacity);
				if (needsEci) {
					bits.append(7, 4);
					bits.append(26, 8);
				}
				bits.append(4, 4);
				bits.append(bytes.length, countBits);
				for (i in 0...bytes.length)
					bits.append(bytes.get(i), 8);
				var end = Std.int(Math.min(bitLength + 4, dataCapacity * 8));
				var padding = (end + 7) >> 3;
				for (i in padding...dataCapacity)
					bits.data.set(i, (i - padding) % 2 == 0 ? 0xEC : 0x11);
				return new LayoutQr(version, interleave(bits.data, version)).modules;
			}
		}
		return null;
	}

	final size:Int;
	final modules:Array<Array<Bool>>;
	final reserved:Array<Array<Bool>>;

	function new(version:Int, codewords:Array<Int>) {
		size = version * 4 + 17;
		modules = [for (_ in 0...size) [for (_ in 0...size) false]];
		reserved = [for (_ in 0...size) [for (_ in 0...size) false]];
		drawPatterns(version);
		drawFormat(0);
		drawData(codewords);
		var bestMask = 0;
		var bestPenalty = 0x7FFFFFFF;
		for (mask in 0...8) {
			drawFormat(mask);
			applyMask(mask);
			var penalty = maskPenalty();
			if (penalty < bestPenalty) {
				bestMask = mask;
				bestPenalty = penalty;
			}
			applyMask(mask);
		}
		drawFormat(bestMask);
		applyMask(bestMask);
	}

	function drawPatterns(version:Int):Void {
		for (i in 0...size) {
			setPattern(6, i, i % 2 == 0);
			setPattern(i, 6, i % 2 == 0);
		}
		drawFinder(3, 3);
		drawFinder(size - 4, 3);
		drawFinder(3, size - 4);
		if (version > 1) {
			var count = Std.int(version / 7) + 2;
			var step = Math.ceil((version * 4 + 4) / (count * 2 - 2)) * 2;
			var last = count - 1;
			var centers = [6];
			for (i in 1...count)
				centers.push(size - 7 - (last - i) * step);
			for (i in 0...count)
				for (j in 0...count) {
					if ((i == 0 && (j == 0 || j == last)) || (i == last && j == 0))
						continue;
					for (dy in -2...3)
						for (dx in -2...3)
							setPattern(centers[i] + dx, centers[j] + dy, Math.max(Math.abs(dx), Math.abs(dy)) != 1);
				}
		}
		if (version >= 7) {
			var remainder = version;
			for (_ in 0...12)
				remainder = (remainder << 1) ^ ((remainder >>> 11) * 0x1F25);
			var bits = (version << 12) | remainder;
			for (i in 0...18) {
				var x = size - 11 + i % 3;
				var y = Std.int(i / 3);
				setPattern(x, y, bit(bits, i));
				setPattern(y, x, bit(bits, i));
			}
		}
	}

	function drawFinder(cx:Int, cy:Int):Void {
		for (dy in -4...5)
			for (dx in -4...5) {
				var x = cx + dx;
				var y = cy + dy;
				if (x >= 0 && x < size && y >= 0 && y < size) {
					var distance = Math.max(Math.abs(dx), Math.abs(dy));
					setPattern(x, y, distance != 2 && distance != 4);
				}
			}
	}

	function drawFormat(mask:Int):Void {
		var remainder = mask;
		for (_ in 0...10)
			remainder = (remainder << 1) ^ ((remainder >>> 9) * 0x537);
		var bits = ((mask << 10) | remainder) ^ 0x5412;
		var positions = [0, 1, 2, 3, 4, 5, 7, 8];
		for (i in 0...8) {
			setPattern(8, positions[i], bit(bits, i));
			setPattern(size - 1 - i, 8, bit(bits, i));
		}
		for (i in 8...15) {
			setPattern(i == 8 ? 7 : 14 - i, 8, bit(bits, i));
			setPattern(8, size - 15 + i, bit(bits, i));
		}
		setPattern(8, size - 8, true);
	}

	inline function setPattern(x:Int, y:Int, dark:Bool):Void {
		modules[y][x] = dark;
		reserved[y][x] = true;
	}

	function drawData(codewords:Array<Int>):Void {
		var index = 0;
		var right = size - 1;
		var upward = true;
		while (right > 0) {
			if (right == 6)
				right--;
			for (row in 0...size) {
				var y = upward ? size - 1 - row : row;
				for (column in 0...2) {
					var x = right - column;
					if (!reserved[y][x] && index < codewords.length * 8) {
						modules[y][x] = bit(codewords[index >> 3], 7 - (index & 7));
						index++;
					}
				}
			}
			right -= 2;
			upward = !upward;
		}
	}

	function applyMask(mask:Int):Void {
		for (y in 0...size)
			for (x in 0...size) {
				if (reserved[y][x])
					continue;
				var product = x * y;
				var invert = switch (mask) {
					case 0: (x + y) % 2 == 0;
					case 1: y % 2 == 0;
					case 2: x % 3 == 0;
					case 3: (x + y) % 3 == 0;
					case 4: (Std.int(x / 3) + Std.int(y / 2)) % 2 == 0;
					case 5: product % 2 + product % 3 == 0;
					case 6: (product % 2 + product % 3) % 2 == 0;
					case _: ((x + y) % 2 + product % 3) % 2 == 0;
				};
				if (invert)
					modules[y][x] = !modules[y][x];
			}
	}

	function maskPenalty():Int {
		var score = 0;
		var darkCount = 0;
		for (y in 0...size) {
			score += linePenalty(modules[y]);
			score += linePenalty([for (x in 0...size) modules[x][y]]);
			for (x in 0...size) {
				var dark = modules[y][x];
				if (dark)
					darkCount++;
				if (x > 0 && y > 0 && dark == modules[y - 1][x] && dark == modules[y][x - 1] && dark == modules[y - 1][x - 1])
					score += 3;
			}
		}
		return score + 10 * (Math.ceil(Math.abs(darkCount * 20 - size * size * 10) / (size * size)) - 1);
	}

	function linePenalty(line:Array<Bool>):Int {
		var runs = [size];
		var dark = false;
		var length = 0;
		var score = 0;
		for (module in line) {
			if (module != dark) {
				runs[runs.length - 1] += length;
				runs.push(0);
				dark = module;
				length = 0;
			}
			length++;
			if (length == 5)
				score += 3;
			else if (length > 5)
				score++;
		}
		runs[runs.length - 1] += length;
		if (dark)
			runs.push(0);
		runs[runs.length - 1] += size;
		var i = 1;
		while (i + 5 < runs.length) {
			var n = runs[i];
			if (runs[i + 1] == n && runs[i + 2] == n * 3 && runs[i + 3] == n && runs[i + 4] == n) {
				var before = runs[i - 1];
				var after = runs[i + 5];
				if (before >= 4 * n && after >= n)
					score += 40;
				if (after >= 4 * n && before >= n)
					score += 40;
			}
			i += 2;
		}
		return score;
	}

	static function interleave(data:Bytes, version:Int):Array<Int> {
		var blocks = BLOCK_COUNT[version];
		var eccLength = ECC_LENGTH[version];
		var shortLength = Std.int(data.length / blocks);
		var shortCount = blocks - data.length % blocks;
		var divisor = [for (_ in 0...eccLength) 0];
		divisor[eccLength - 1] = 1;
		var root = 1;
		for (_ in 0...eccLength) {
			for (i in 0...eccLength) {
				divisor[i] = multiply(divisor[i], root);
				if (i + 1 < eccLength)
					divisor[i] ^= divisor[i + 1];
			}
			root = multiply(root, 2);
		}
		var dataBlocks = [];
		var errorBlocks = [];
		var offset = 0;
		for (block in 0...blocks) {
			var length = shortLength + (block < shortCount ? 0 : 1);
			var part = data.sub(offset, length);
			dataBlocks.push(part);
			var remainder = [for (_ in 0...eccLength) 0];
			for (i in 0...length) {
				var factor = part.get(i) ^ remainder[0];
				for (j in 0...eccLength) {
					var next = j + 1 < eccLength ? remainder[j + 1] : 0;
					remainder[j] = next ^ multiply(divisor[j], factor);
				}
			}
			errorBlocks.push(remainder);
			offset += length;
		}
		var result = [];
		for (i in 0...shortLength + 1)
			for (part in dataBlocks)
				if (i < part.length)
					result.push(part.get(i));
		for (i in 0...eccLength)
			for (remainder in errorBlocks)
				result.push(remainder[i]);
		return result;
	}

	/** Multiplication in the finite field used for Reed–Solomon error correction. */
	static function multiply(a:Int, b:Int):Int {
		var result = 0;
		for (i in 0...8) {
			result = (result << 1) ^ ((result >>> 7) * 0x11D);
			if (bit(b, 7 - i))
				result ^= a;
		}
		return result;
	}

	static inline function bit(value:Int, shift:Int):Bool {
		return ((value >>> shift) & 1) != 0;
	}
}

private class QrBits {
	/** Packed bits written to the buffer. */
	public final data:Bytes;
	var length = 0;

	/** Allocates a zero-filled bit buffer. */
	public function new(capacity:Int) {
		data = Bytes.alloc(capacity);
	}

	/** Appends the requested low bits, most significant first. */
	public function append(value:Int, count:Int):Void {
		for (i in 0...count) {
			var index = length >> 3;
			var bit = (value >>> (count - 1 - i)) & 1;
			data.set(index, data.get(index) | (bit << (7 - (length & 7))));
			length++;
		}
	}
}
