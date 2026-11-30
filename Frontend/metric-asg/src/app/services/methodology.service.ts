import { HttpClient } from '@angular/common/http';
import { Injectable } from '@angular/core';
import { Methodology } from '../models/methodology';
import { BaseService } from './base.service';

@Injectable({
  providedIn: 'root'
})
export class MethodologyService
  extends BaseService<Methodology> {

  constructor(http: HttpClient) {
    super(http, 'methodologies');
  }
}
