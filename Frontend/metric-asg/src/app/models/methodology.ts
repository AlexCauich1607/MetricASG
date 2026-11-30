export type MethodologyStatus =
  | 'DRAFT'
  | 'PUBLISHED'
  | 'ARCHIVED';

export interface Methodology {
  id: number;
  name: string;
  version: string;
  status: MethodologyStatus;
  is_active: boolean;
}
