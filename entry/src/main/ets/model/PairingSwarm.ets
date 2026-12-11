export interface PairingMark {
  x: number;
  y: number;
  size: number;
}

export interface PairingSwarmGrid {
  dots: PairingMark[];
  finders: PairingMark[];
}

class PairingRaster {
  private readonly pixels: Uint8ClampedArray;
  readonly width: number;
  readonly height: number;

  constructor(pixels: Uint8ClampedArray, width: number, height: number) {
    this.pixels = pixels;
    this.width = width;
    this.height = height;
  }

  dark(x: number, y: number): boolean {
    return this.pixels[(y * this.width + x) * 4] < 128;
  }

  timing(left: number, top: number, stepX: number, stepY: number, modules: number): boolean {
    const timingX = Math.floor(left + 6.5 * stepX);
    const timingY = Math.floor(top + 6.5 * stepY);
    for (let module = 8; module < modules - 8; module++) {
      const expected = module % 2 === 0;
      const x = Math.floor(left + (module + 0.5) * stepX);
      const y = Math.floor(top + (module + 0.5) * stepY);
      if (this.dark(x, timingY) !== expected || this.dark(timingX, y) !== expected) { return false; }
    }
    return true;
  }

  finder(left: number, top: number, stepX: number, stepY: number): boolean {
    for (let row = 0; row < 7; row++) {
      for (let column = 0; column < 7; column++) {
        const ring = row === 0 || row === 6 || column === 0 || column === 6;
        const center = row >= 2 && row <= 4 && column >= 2 && column <= 4;
        if (this.dark(Math.floor(left + (column + 0.5) * stepX), Math.floor(top + (row + 0.5) * stepY)) !==
          (ring || center)) { return false; }
      }
    }
    return true;
  }
}

export function readPairingSwarm(pixels: Uint8ClampedArray, width: number, height: number): PairingSwarmGrid {
  const raster = new PairingRaster(pixels, width, height);
  if (width < 21 || height < 21 || pixels.length !== width * height * 4) {
    throw new Error('Invalid pairing QR raster');
  }
  let top = 0;
  let left = 0;
  while (top < height) {
    left = 0;
    while (left < width && !raster.dark(left, top)) { left++; }
    if (left < width) { break; }
    top++;
  }
  if (top === height) { throw new Error('Pairing QR raster is blank'); }
  let right = width - 1;
  while (right > left && !raster.dark(right, top)) { right--; }
  let finderEnd = left;
  while (finderEnd <= right && raster.dark(finderEnd, top)) { finderEnd++; }

  const across = right - left + 1;
  const finderWidth = finderEnd - left;
  const sampleColumn = left + Math.floor(finderWidth / 14);
  let bottom = height - 1;
  while (bottom > top && !raster.dark(sampleColumn, bottom)) { bottom--; }
  const down = bottom - top + 1;
  // Each QR version adds four modules. Confirm all three 7×7 finder patterns before sampling.
  let modules = 0;
  for (let count = 21; count <= 177 && count <= Math.min(across, down); count += 4) {
    const stepX = across / count;
    const stepY = down / count;
    if (Math.abs(finderWidth - 7 * stepX) > 1.5) { continue; }
    if (raster.finder(left, top, stepX, stepY) &&
      raster.finder(left + (count - 7) * stepX, top, stepX, stepY) &&
      raster.finder(left, top + (count - 7) * stepY, stepX, stepY) &&
      raster.timing(left, top, stepX, stepY, count)) {
      modules = count;
      break;
    }
  }
  if (!modules) { throw new Error('Pairing QR finder patterns did not match'); }

  const stepX = across / modules;
  const stepY = down / modules;
  const size = Math.min(stepX / width, stepY / height);
  const dots: PairingMark[] = [];
  for (let row = 0; row < modules; row++) {
    for (let column = 0; column < modules; column++) {
      if ((row < 7 && (column < 7 || column >= modules - 7)) ||
        (row >= modules - 7 && column < 7)) { continue; }
      const x = left + (column + 0.5) * stepX;
      const y = top + (row + 0.5) * stepY;
      if (raster.dark(Math.floor(x), Math.floor(y))) { dots.push({ x: x / width, y: y / height, size }); }
    }
  }
  const firstX = (left + 3.5 * stepX) / width;
  const firstY = (top + 3.5 * stepY) / height;
  const finders: PairingMark[] = [
    { x: firstX, y: firstY, size: size * 7 },
    { x: (right + 1 - 3.5 * stepX) / width, y: firstY, size: size * 7 },
    { x: firstX, y: (bottom + 1 - 3.5 * stepY) / height, size: size * 7 }
  ];
  return { dots, finders };
}
