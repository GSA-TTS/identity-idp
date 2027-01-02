import { join, basename, extname } from 'path';
import { promises as fs } from 'fs';

/**
 * Rough approximation of assumed mime type by file extension. This is very incomplete, and assumes
 * files which would be used as fixtures. For a more complete implementation, consider pulling in a
 * package like `mime-types`.
 *
 * @see https://www.npmjs.com/package/mime-types
 */
const MIME_TYPES_BY_EXTENSION: Record<string, string> = {
  '.jpg': 'image/jpeg',
};

export type LoginGovTestFile = File & { rawBuffer: Buffer };

export function getFixture(fixturePath: string): Promise<Buffer>;
export function getFixture(fixturePath: string, encoding: BufferEncoding): Promise<string>;
export function getFixture(
  fixturePath: string,
  encoding?: BufferEncoding,
): Promise<Buffer | string>;
export function getFixture(fixturePath: string, encoding?: BufferEncoding) {
  const path = join(__dirname, '../../fixtures', fixturePath);
  return fs.readFile(path, encoding);
}

/**
 * @param fixturePath Path relative fixtures directory.
 */
export async function getFixtureFile(fixturePath: string): Promise<LoginGovTestFile> {
  const rawBuffer = await getFixture(fixturePath);
  const type = MIME_TYPES_BY_EXTENSION[extname(fixturePath)];
  const file = new window.File([rawBuffer], basename(fixturePath), { type });
  return Object.assign(file, { rawBuffer });
}

/**
 * @return Data URL
 */
export function createObjectURLAsDataURL(file: LoginGovTestFile): string {
  return `data:${file.type};base64,${file.rawBuffer.toString('base64')}`;
}
