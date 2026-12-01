import { Component } from '@angular/core';
import { UiStateComponent } from '../../../../shared/ui-state/ui-state.component';

@Component({
  selector: 'app-users-skeleton', standalone: true, imports: [UiStateComponent],
  styleUrl: './users-skeleton.component.scss',

  templateUrl: './users-skeleton.component.html'
})
export class UsersSkeletonComponent {}
