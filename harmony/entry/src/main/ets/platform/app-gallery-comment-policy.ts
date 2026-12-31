export type AppGalleryCommentStatus =
  | 'shown'
  | 'already_commented'
  | 'limit_reached'
  | 'not_signed_in'
  | 'unavailable';

export function mapAppGalleryCommentErrorCode(code: number | undefined): AppGalleryCommentStatus {
  if (code === 1021500006) {
    return 'not_signed_in';
  }
  if (code === 1021500007 || code === 1021500009) {
    return 'already_commented';
  }
  if (code === 1021500008) {
    return 'limit_reached';
  }
  return 'unavailable';
}
