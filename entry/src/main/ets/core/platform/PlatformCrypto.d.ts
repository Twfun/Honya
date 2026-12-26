export function sha256Hex(bytes: Uint8Array): Promise<string>;
export function createAuthChallenge(): Uint8Array;
export function verifyManifestSignature(publicKey: Uint8Array, payload: Uint8Array, signature: Uint8Array): Promise<boolean>;
