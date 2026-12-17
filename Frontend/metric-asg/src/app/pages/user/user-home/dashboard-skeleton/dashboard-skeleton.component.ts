import {
    ChangeDetectionStrategy,
    Component,
    Input
} from '@angular/core';


export type DashboardSkeletonVariant = 'context' | 'results';

@Component({
    selector: 'app-dashboard-skeleton',
    standalone: true,
    imports: [],
    templateUrl: './dashboard-skeleton.component.html',
    styleUrl: './dashboard-skeleton.component.scss',
    changeDetection: ChangeDetectionStrategy.OnPush
})
export class DashboardSkeletonComponent {

    @Input() variant: DashboardSkeletonVariant = 'results';

    readonly cards = [0, 1, 2, 3];

}