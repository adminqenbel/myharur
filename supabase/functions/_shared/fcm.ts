type FcmError = {
  error?: {
    details?: { '@type'?: string; errorCode?: string }[];
  };
};

// INVALID_ARGUMENT and NOT_FOUND also describe configuration and payload
// errors. Only Firebase's token-specific UNREGISTERED detail invalidates a token.
export function isUnregisteredToken(body: FcmError): boolean {
  return body?.error?.details?.some(detail =>
    detail['@type'] === 'type.googleapis.com/google.firebase.fcm.v1.FcmError' &&
    detail.errorCode === 'UNREGISTERED'
  ) === true;
}
