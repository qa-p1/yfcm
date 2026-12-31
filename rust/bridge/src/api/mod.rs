pub mod depth;
pub mod desk;
pub mod easel;
pub mod export;
pub mod fake;
pub mod frame;
pub mod live;
pub mod long;
pub mod many;
pub mod own;
pub mod page;
pub mod photo;

#[flutter_rust_bridge::frb(init)]
pub fn init_app() {}
