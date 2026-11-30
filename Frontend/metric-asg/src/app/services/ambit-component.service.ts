import { HttpClient } from '@angular/common/http';
import { Injectable } from '@angular/core';
import { AmbitComponent } from '../models/ambit-component';
import { BaseService } from './base.service';

@Injectable({
  providedIn: 'root'
})
export class AmbitComponentService
  extends BaseService<AmbitComponent> {

  constructor(http: HttpClient) {
    super(http, 'ambit-components');
  }
}
